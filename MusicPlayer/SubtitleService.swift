//
//  SubtitleService.swift
//  MusicPlayer
//
//  迅雷字幕接口：按片名自动匹配在线字幕，下载到本地缓存供 FSPlayer 挂载
//

import Foundation

// 一条在线字幕候选
struct SubtitleCandidate: Identifiable, Hashable {
    let id = UUID()
    let name: String          // 字幕文件名
    let ext: String           // srt / ass / vtt
    let url: String           // 直链
    let languages: [String]
    let duration: Int64       // 毫秒
    let extraName: String
    let score: Int

    var displayName: String {
        var parts: [String] = []
        if let first = languages.first, !first.isEmpty { parts.append(first) }
        if !extraName.isEmpty { parts.append(extraName) }
        let suffix = parts.joined(separator: " · ")
        return suffix.isEmpty ? name : "\(name)（\(suffix)）"
    }
}

class SubtitleService {

    // MARK: - 按片名搜索迅雷字幕
    /// 接口：https://api-shoulei-ssl.xunlei.com/oracle/subtitle?name=<片名>
    static func search(name: String, completion: @escaping (Result<[SubtitleCandidate], Error>) -> Void) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            completion(.success([]))
            return
        }
        guard let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://api-shoulei-ssl.xunlei.com/oracle/subtitle?name=\(encoded)") else {
            completion(.failure(subError("字幕搜索地址无效")))
            return
        }

        var req = URLRequest(url: url)
        req.timeoutInterval = 10
        req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        URLSession.shared.dataTask(with: req) { data, response, error in
            if let error = error {
                completion(.failure(error))
                return
            }
            guard let data = data else {
                completion(.failure(subError("字幕服务无响应")))
                return
            }
            let candidates = parse(data: data)
            completion(.success(candidates))
        }.resume()
    }

    // MARK: - 下载字幕到本地缓存
    static func download(candidate: SubtitleCandidate,
                         completion: @escaping (Result<URL, Error>) -> Void) {
        guard let url = URL(string: candidate.url) else {
            completion(.failure(subError("字幕链接无效")))
            return
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: req) { data, response, error in
            if let error = error {
                completion(.failure(error))
                return
            }
            guard let data = data, !data.isEmpty else {
                completion(.failure(subError("字幕内容为空")))
                return
            }
            // 迅雷返回的 srt 常为 GBK，尝试转 UTF-8；失败则原样写入，FSPlayer 亦可解析
            let text = decodeSubtitleText(data)
            let ext = candidate.ext.isEmpty ? "srt" : candidate.ext
            let fileName = "\(UUID().uuidString).\(ext)"
            let dir = subtitleDir()
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let dest = dir.appendingPathComponent(fileName)
            do {
                try text.data(using: .utf8)?.write(to: dest)
                completion(.success(dest))
            } catch {
                completion(.failure(error))
            }
        }.resume()
    }

    // MARK: - JSON 解析
    private static func parse(data: Data) -> [SubtitleCandidate] {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        guard let code = obj["code"] as? Int, code == 0 else { return [] }
        guard let arr = obj["data"] as? [[String: Any]] else { return [] }

        var result: [SubtitleCandidate] = []
        for item in arr {
            guard let url = item["url"] as? String, !url.isEmpty else { continue }
            let name = item["name"] as? String ?? "在线字幕"
            let ext = item["ext"] as? String ?? "srt"
            let languages = item["languages"] as? [String] ?? []
            let duration = item["duration"] as? Int64 ?? 0
            let extraName = item["extra_name"] as? String ?? ""
            let score = item["score"] as? Int ?? 0
            // 优先 srt/ass/vtt 文本字幕，FSPlayer 均可挂载
            let lower = ext.lowercased()
            guard ["srt", "ass", "ssa", "vtt"].contains(lower) else { continue }
            result.append(SubtitleCandidate(name: name, ext: lower, url: url,
                                            languages: languages, duration: duration,
                                            extraName: extraName, score: score))
        }
        return result
    }

    // MARK: - 编码转换：GBK -> UTF-8
    private static func decodeSubtitleText(_ data: Data) -> String {
        if let utf8 = String(data: data, encoding: .utf8) {
            return normalized(utf8)
        }
        let gbk = String.Encoding(rawValue: UInt(CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GBK_95.rawValue))))
        let gb18030 = String.Encoding(rawValue: UInt(CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))))
        for encoding in [gb18030, gbk, .shiftJIS] {
            if let s = String(data: data, encoding: encoding) {
                return normalized(s)
            }
        }
        return String(decoding: data, as: UTF8.self)
    }

    /// 去掉 BOM，统一换行
    private static func normalized(_ s: String) -> String {
        var text = s
        if text.first == "\u{FEFF}" { text = String(text.dropFirst()) }
        return text.replacingOccurrences(of: "\r\n", with: "\n")
    }

    static func subtitleDir() -> URL {
        let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("subtitles", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    /// 清理过期字幕缓存（保留最近 30 天）
    static func cleanExpired(days: Int = 30) {
        let dir = subtitleDir()
        let cutoff = Date().addingTimeInterval(-Double(days) * 86400)
        guard let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.creationDateKey]) else { return }
        for f in files {
            if let created = (try? f.resourceValues(forKeys: [.creationDateKey]))?.creationDate,
               created < cutoff {
                try? FileManager.default.removeItem(at: f)
            }
        }
    }

    private static func subError(_ msg: String) -> Error {
        NSError(domain: "Subtitle", code: -1, userInfo: [NSLocalizedDescriptionKey: msg])
    }
}
