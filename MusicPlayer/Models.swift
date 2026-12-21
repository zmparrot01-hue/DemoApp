//
//  Models.swift
//  MusicPlayer
//
//  数据模型
//

import Foundation

struct Song: Identifiable, Codable, Equatable, Hashable {
    let id: UUID
    var title: String
    var artist: String
    var album: String
    var duration: Int          // 秒
    var quality: String        // 音质描述
    var fileName: String?      // 本地文件名（可选）

    init(id: UUID = UUID(), title: String, artist: String, album: String = "",
         duration: Int, quality: String = "FLAC · 24bit / 96kHz", fileName: String? = nil) {
        self.id = id
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.quality = quality
        self.fileName = fileName
    }

    var durationText: String {
        Self.formatTime(duration)
    }

    static func formatTime(_ seconds: Int) -> String {
        let s = max(0, seconds)
        return String(format: "%02d:%02d", s / 60, s % 60)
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

// 三步进度
enum UploadStep: Int, Codable {
    case newCategory = 1
    case enterCategory = 2
    case uploadMusic = 3
}
