//
//  SMBApiService.swift
//  MusicPlayer
//
//  SMB 资源库：基于 SMBClient（纯 Swift，SMB2）实现连接、列目录、下载
//  FSPlayer 负责解码播放，SMB 文件先下载到 App 缓存再交给播放器
//

import Foundation
import SMBClient

class SMBApiService {

    // MARK: - 统一错误
    private static func smbError(_ msg: String, code: Int = -1) -> Error {
        NSError(domain: "SMB", code: code, userInfo: [NSLocalizedDescriptionKey: msg])
    }

    /// 把 SMBClient 抛出的错误转成可读文案
    private static func readable(_ error: Error) -> String {
        let ns = error as NSError
        let msg = ns.localizedDescription
        if msg.lowercased().contains("timed out") || msg.lowercased().contains("timeout") {
            return "连接超时，请检查主机地址与网络"
        }
        if msg.lowercased().contains("refused") {
            return "连接被拒绝，请检查端口 445 与共享服务是否开启"
        }
        if msg.lowercased().contains("password") || msg.lowercased().contains("credential") || ns.code == 3221225524 {
            return "账号或密码错误"
        }
        return msg
    }

    // MARK: - 测试连接（登录 + 连接共享）
    static func testConnection(config: SMBConfig, completion: @escaping (Result<Void, Error>) -> Void) {
        guard !config.host.trimmingCharacters(in: .whitespaces).isEmpty else {
            completion(.failure(smbError("请填写主机地址")))
            return
        }
        guard !config.share.trimmingCharacters(in: .whitespaces).isEmpty else {
            completion(.failure(smbError("请填写共享名")))
            return
        }
        Task {
            let client = SMBClient(host: config.host, port: config.port)
            do {
                try await client.login(username: config.username.isEmpty ? nil : config.username,
                                       password: config.password.isEmpty ? nil : config.password)
                try await client.connectShare(config.share)
                try? await client.logoff()
                DispatchQueue.main.async { completion(.success(())) }
            } catch {
                DispatchQueue.main.async { completion(.failure(smbError(readable(error)))) }
            }
        }
    }

    // MARK: - 列出共享目录
    static func listShares(config: SMBConfig, completion: @escaping (Result<[String], Error>) -> Void) {
        Task {
            let client = SMBClient(host: config.host, port: config.port)
            do {
                try await client.login(username: config.username.isEmpty ? nil : config.username,
                                       password: config.password.isEmpty ? nil : config.password)
                let shares = try await client.listShares()
                try? await client.logoff()
                DispatchQueue.main.async { completion(.success(shares.map { $0.name })) }
            } catch {
                DispatchQueue.main.async { completion(.failure(smbError(readable(error)))) }
            }
        }
    }

    // MARK: - 列出目录（文件夹 + 音视频文件），复用 WebDAVItem 结构
    /// path 为共享内相对路径（不含共享名）
    static func listItems(config: SMBConfig, path: String,
                          completion: @escaping (Result<[WebDAVItem], Error>) -> Void) {
        Task {
            let client = SMBClient(host: config.host, port: config.port)
            do {
                try await client.login(username: config.username.isEmpty ? nil : config.username,
                                       password: config.password.isEmpty ? nil : config.password)
                try await client.connectShare(config.share)
                let files = try await client.listDirectory(path: path)
                try? await client.logoff()

                let base = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                var items: [WebDAVItem] = []
                for f in files where !f.name.hasPrefix(".") && f.name != "." && f.name != ".." {
                    let rel = base.isEmpty ? f.name : "\(base)/\(f.name)"
                    let isDir = f.isDirectory
                    if !isDir && !Song.isMediaFile(f.name) { continue }
                    items.append(WebDAVItem(name: f.name, href: rel,
                                            size: Int64(f.size), isDirectory: isDir,
                                            modifiedDate: f.lastWriteTime))
                }
                DispatchQueue.main.async { completion(.success(items)) }
            } catch {
                DispatchQueue.main.async { completion(.failure(smbError(readable(error)))) }
            }
        }
    }

    // MARK: - 下载文件到本地缓存
    static func download(item: WebDAVItem, config: SMBConfig,
                         progress: @escaping (Double) -> Void,
                         completion: @escaping (Result<URL, Error>) -> Void) {
        let rel = item.href.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        Task {
            let client = SMBClient(host: config.host, port: config.port)
            do {
                try await client.login(username: config.username.isEmpty ? nil : config.username,
                                       password: config.password.isEmpty ? nil : config.password)
                try await client.connectShare(config.share)
                let data = try await client.download(path: rel) { p in
                    DispatchQueue.main.async { progress(p) }
                }
                try? await client.logoff()

                let ext = (item.name as NSString).pathExtension.lowercased()
                let fileName = "\(UUID().uuidString).\(ext.isEmpty ? "media" : ext)"
                let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                    .appendingPathComponent("smbcache", isDirectory: true)
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let dest = dir.appendingPathComponent(fileName)
                try data.write(to: dest)
                DispatchQueue.main.async {
                    progress(1.0)
                    completion(.success(dest))
                }
            } catch {
                DispatchQueue.main.async { completion(.failure(smbError(readable(error)))) }
            }
        }
    }
}
