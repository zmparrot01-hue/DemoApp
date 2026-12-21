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
    var fileName: String?         // Documents 中的文件名（真实导入）
    var artworkFile: String?      // Documents 中缓存的封面文件名

    init(id: UUID = UUID(), title: String, artist: String = "未知艺术家", album: String = "",
         duration: Double = 0, quality: String = "本地文件", fileName: String? = nil,
         artworkFile: String? = nil) {
        self.id = id
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.quality = quality
        self.fileName = fileName
        self.artworkFile = artworkFile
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

struct Category: Identifiable, Codable, Equatable {
    let id: UUID
    var name: String
    var songs: [Song]

    init(id: UUID = UUID(), name: String, songs: [Song] = []) {
        self.id = id
        self.name = name
        self.songs = songs
    }
}

// 自动停止状态
struct AutoStopState: Codable, Equatable {
    var enabled: Bool
    var hours: Int
    var stopDate: Date?        // 计算的停止时刻

    static let disabled = AutoStopState(enabled: false, hours: 0, stopDate: nil)
}

// 循环模式
enum RepeatMode: Int, Codable {
    case off = 0
    case all = 1
    case one = 2
}
