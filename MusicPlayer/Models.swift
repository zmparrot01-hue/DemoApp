//
//  Models.swift
//  MusicPlayer
//
//  数据模型
//

import Foundation
import UIKit

struct Song: Identifiable, Codable, Equatable, Hashable {
    let id: UUID
    var title: String
    var artist: String
    var album: String
    var duration: Double          // 秒（真实时长）
    var quality: String           // 音质描述
    var fileName: String?         // Documents/imported 中的文件名（本地）
    var artworkFile: String?      // Documents/artwork 中缓存的封面文件名
    var remoteURL: String?        // WebDAV / SMB 远端资源唯一 URL（供缓存与去重）
    var isVideo: Bool = false     // 是否为视频文件
    var sourceType: String = "local"  // local / webdav / smb
    var fileDate: Date? = nil     // 文件修改日期（用于「按日期排序」，越新越靠前）

    init(id: UUID = UUID(), title: String, artist: String = "未知艺术家", album: String = "",
         duration: Double = 0, quality: String = "本地文件", fileName: String? = nil,
         artworkFile: String? = nil, remoteURL: String? = nil, isVideo: Bool = false,
         sourceType: String = "local", fileDate: Date? = nil) {
        self.id = id
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.quality = quality
        self.fileName = fileName
        self.artworkFile = artworkFile
        self.remoteURL = remoteURL
        self.isVideo = isVideo
        self.sourceType = sourceType
        self.fileDate = fileDate
    }

    enum CodingKeys: String, CodingKey {
        case id, title, artist, album, duration, quality, fileName, artworkFile, remoteURL, isVideo, sourceType, fileDate
    }

    /// 根据扩展名判断是否为视频（用于导入与远端目录）
    static let videoExtensions: Set<String> = ["mp4", "mov", "m4v", "avi", "mkv", "ts", "wmv", "flv", "webm", "mpg", "mpeg", "3gp"]
    static let audioExtensions: Set<String> = ["mp3", "m4a", "aac", "wav", "flac", "ogg", "aiff", "aif", "alac", "wma"]
    static func isVideoFile(_ name: String) -> Bool {
        videoExtensions.contains((name as NSString).pathExtension.lowercased())
    }
    static func isMediaFile(_ name: String) -> Bool {
        let ext = (name as NSString).pathExtension.lowercased()
        return videoExtensions.contains(ext) || audioExtensions.contains(ext)
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        title = (try? c.decode(String.self, forKey: .title)) ?? ""
        artist = (try? c.decode(String.self, forKey: .artist)) ?? "未知艺术家"
        album = (try? c.decode(String.self, forKey: .album)) ?? ""
        duration = (try? c.decode(Double.self, forKey: .duration)) ?? 0
        quality = (try? c.decode(String.self, forKey: .quality)) ?? "本地文件"
        fileName = try? c.decode(String.self, forKey: .fileName)
        artworkFile = try? c.decode(String.self, forKey: .artworkFile)
        remoteURL = try? c.decode(String.self, forKey: .remoteURL)
        isVideo = (try? c.decode(Bool.self, forKey: .isVideo)) ?? false
        sourceType = (try? c.decode(String.self, forKey: .sourceType)) ?? "local"
        fileDate = try? c.decode(Date.self, forKey: .fileDate)
    }

    var durationText: String {
        Self.formatTime(duration)
    }

    static func formatTime(_ seconds: Double) -> String {
        let s = max(0, Int(seconds))
        return String(format: "%02d:%02d", s / 60, s % 60)
    }

    static func countdownText(_ seconds: Int) -> String {
        let s = max(0, seconds)
        let h = s / 3600
        let m = (s % 3600) / 60
        let sec = s % 60
        return String(format: "%02d:%02d:%02d", h, m, sec)
    }
}

// 分类来源
enum CategorySource: String, Codable {
    case local = "local"
    case webdav = "webdav"
    case smb = "smb"
}

// SMB 连接配置
struct SMBConfig: Codable, Equatable, Hashable {
    var host: String          // 主机地址（不含 \\ 与端口）
    var port: Int             // 默认 445
    var share: String         // 共享名，如 Public / media
    var path: String          // 共享内路径，如 /电影
    var username: String
    var password: String

    init(host: String, port: Int = 445, share: String = "", path: String = "/",
         username: String = "", password: String = "") {
        self.host = host
        self.port = port
        self.share = share
        self.path = path
        self.username = username
        self.password = password
    }

    /// 规范化共享内路径：去掉首尾分隔符，SMB 协议使用反斜杠 \（与 WebDAV 的 / 不同）
    var normalizedPath: String {
        var p = path.trimmingCharacters(in: .whitespacesAndNewlines)
        p = p.trimmingCharacters(in: CharacterSet(charactersIn: "/\\"))
        return p.replacingOccurrences(of: "/", with: "\\")
    }

    var displayAddress: String {
        "\\\\\(host)\\\(share)\(path)"
    }

    /// 远端资源唯一标识，作为 Song.remoteURL 与缓存 key（URL 形式统一用 /，与 SMB 底层路径分隔符无关）
    func remoteURLString(for filePath: String) -> String {
        let clean = filePath.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/\\"))
            .replacingOccurrences(of: "\\", with: "/")
        return "smb://\(host):\(port)/\(share)/\(clean)"
    }
}

// WebDAV 连接配置
struct WebDAVConfig: Codable, Equatable, Hashable {
    var host: String          // 主机地址（不含协议和端口），如 192.168.1.100
    var port: Int             // 端口，如 80 / 8080 / 5006
    var path: String          // 目录路径，如 /music
    var username: String
    var password: String
    var useHTTPS: Bool = false

    init(host: String, port: Int = 80, path: String = "/", username: String = "",
         password: String = "", useHTTPS: Bool = false) {
        self.host = host
        self.port = port
        self.path = path
        self.username = username
        self.password = password
        self.useHTTPS = useHTTPS
    }

    var baseURL: String {
        let scheme = useHTTPS ? "https" : "http"
        var p = path.trimmingCharacters(in: .whitespaces)
        if p.isEmpty { p = "/" }
        if !p.hasPrefix("/") { p = "/" + p }
        if p.count > 1 && p.hasSuffix("/") { p = String(p.dropLast()) }
        return "\(scheme)://\(host):\(port)\(p)"
    }

    var displayAddress: String {
        let scheme = useHTTPS ? "https" : "http"
        return "\(scheme)://\(host):\(port)\(path)"
    }
}

struct Category: Identifiable, Codable, Equatable {
    let id: UUID
    var name: String
    var songs: [Song]
    var source: CategorySource
    var webdav: WebDAVConfig?
    var smb: SMBConfig?

    init(id: UUID = UUID(), name: String, songs: [Song] = [],
         source: CategorySource = .local, webdav: WebDAVConfig? = nil,
         smb: SMBConfig? = nil) {
        self.id = id
        self.name = name
        self.songs = songs
        self.source = source
        self.webdav = webdav
        self.smb = smb
    }

    enum CodingKeys: String, CodingKey {
        case id, name, songs, source, webdav, smb
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        name = (try? c.decode(String.self, forKey: .name)) ?? ""
        songs = (try? c.decode([Song].self, forKey: .songs)) ?? []
        source = (try? c.decode(CategorySource.self, forKey: .source)) ?? .local
        webdav = try? c.decode(WebDAVConfig.self, forKey: .webdav)
        smb = try? c.decode(SMBConfig.self, forKey: .smb)
    }
}

// 网络资源统一配置（下载时分流 WebDAV / SMB）
enum RemoteConfig {
    case webdav(WebDAVConfig)
    case smb(SMBConfig)
}

// 自动停止状态
struct AutoStopState: Codable, Equatable {
    var enabled: Bool
    var hours: Int
    var stopDate: Date?        // 计算的停止时刻

    static let disabled = AutoStopState(enabled: false, hours: 0, stopDate: nil)
}

// 循环模式（旧存档兼容）
enum RepeatMode: Int, Codable {
    case off = 0
    case all = 1
    case one = 2
}

// 统一播放模式：顺序 → 随机 → 列表循环 → 单曲循环
enum PlayMode: Int, Codable {
    case sequential = 0
    case shuffle = 1
    case loopAll = 2
    case loopOne = 3

    var title: String {
        switch self {
        case .sequential: return "顺序播放"
        case .shuffle: return "随机播放"
        case .loopAll: return "列表循环"
        case .loopOne: return "单曲循环"
        }
    }

    var icon: String {
        switch self {
        case .sequential: return "arrow.right"
        case .shuffle: return "shuffle"
        case .loopAll: return "repeat"
        case .loopOne: return "repeat.1"
        }
    }
}
