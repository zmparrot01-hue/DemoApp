//
//  AppState.swift
//  MusicPlayer
//
//  全局状态：分类、播放、自动停止
//

import Foundation
import Combine
import AVFoundation

class AppState: ObservableObject {
    // 分类
    @Published var categories: [Category] = []
    @Published var currentCategoryId: UUID? = nil

    // 播放
    @Published var currentSong: Song?
    @Published var isPlaying: Bool = false
    @Published var progress: Double = 0          // 0...1
    @Published var playedSeconds: Int = 0
    @Published var volume: Double = 0.7
    @Published var isShuffle: Bool = false

    // 自动停止
    @Published var autoStop: AutoStopState = .disabled
    @Published var customHours: Int = 3
    @Published var showAutoStop = false

    // 音频引擎
    private var player: AVAudioPlayer?
    private var progressTimer: AnyCancellable?
    private var stopTimer: AnyCancellable?

    // 局域网地址（不带端口）
    let lanAddress = "http://192.168.1.24"

    private let saveKey = "music_player_state_v1"

    init() {
        loadOrSeed()
        setupProgressTimer()
        setupStopTimer()
    }

    // MARK: - 分类
    var currentCategory: Category? {
        categories.first { $0.id == currentCategoryId }
    }

    var hasEnteredCategory: Bool { currentCategory != nil }

    var currentSongs: [Song] { currentCategory?.songs ?? [] }

    func enterCategory(_ id: UUID) {
        currentCategoryId = id
        if currentSong == nil, let first = currentCategory?.songs.first {
            currentSong = first
        }
        save()
    }

    func addCategory(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let cat = Category(name: trimmed)
        categories.append(cat)
        save()
    }

    func deleteCategory(_ id: UUID) {
        categories.removeAll { $0.id == id }
        if currentCategoryId == id { currentCategoryId = nil }
        save()
    }

    func addSongs(_ songs: [Song], to categoryId: UUID) {
        guard let idx = categories.firstIndex(where: { $0.id == categoryId }) else { return }
        categories[idx].songs.append(contentsOf: songs)
        if currentSong == nil, let first = categories[idx].songs.first {
            currentSong = first
        }
        save()
    }

    // MARK: - 播放
    func play(_ song: Song) {
        currentSong = song
        playedSeconds = 0
        progress = 0
        isPlaying = true
        // 真实音频文件存在时尝试播放
        if let name = song.fileName, let url = documentsURL()?.appendingPathComponent(name) {
            try? player = AVAudioPlayer(contentsOf: url)
            player?.volume = Float(volume)
            player?.play()
        }
    }

    func togglePlay() {
        guard currentSong != nil else { return }
        isPlaying.toggle()
        if isPlaying {
            player?.play()
        } else {
            player?.pause()
        }
    }

    func playNext() {
        let songs = currentSongs
        guard !songs.isEmpty, let cur = currentSong else { return }
        let idx = songs.firstIndex { $0.id == cur.id } ?? 0
        let next = isShuffle ? songs.randomElement() ?? cur : songs[(idx + 1) % songs.count]
        play(next)
    }

    func playPrevious() {
        let songs = currentSongs
        guard !songs.isEmpty, let cur = currentSong else { return }
        let idx = songs.firstIndex { $0.id == cur.id } ?? 0
        let prev = songs[(idx - 1 + songs.count) % songs.count]
        play(prev)
    }

    func seek(to value: Double) {
        progress = value
        guard let song = currentSong else { return }
        playedSeconds = Int(value * Double(song.duration))
        player?.currentTime = Double(playedSeconds)
    }

    func setVolume(_ value: Double) {
        volume = value
        player?.volume = Float(value)
    }

    private func setupProgressTimer() {
        progressTimer = Timer.publish(every: 1, on: .main, in: .common)
            .autoconnect()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self = self, self.isPlaying, let song = self.currentSong else { return }
                if self.player == nil {
                    self.playedSeconds += 1
                    if self.playedSeconds >= song.duration {
                        self.playedSeconds = 0
                        self.playNext()
                    }
                } else if let p = self.player, !p.isPlaying {
                    // 真实音频播放结束
                    self.playNext()
                }
                if song.duration > 0 {
                    self.progress = Double(self.playedSeconds) / Double(song.duration)
                }
            }
    }

    // MARK: - 自动停止
    func applyAutoStop(hours: Int) {
        let date = Date().addingTimeInterval(Double(hours) * 3600)
        autoStop = AutoStopState(enabled: true, hours: hours, stopDate: date)
        customHours = hours
        save()
    }

    func cancelAutoStop() {
        autoStop = .disabled
        save()
    }

    private func setupStopTimer() {
        stopTimer = Timer.publish(every: 1, on: .main, in: .common)
            .autoconnect()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self = self, self.autoStop.enabled, let date = self.autoStop.stopDate else { return }
                if Date() >= date {
                    self.isPlaying = false
                    self.player?.pause()
                    self.autoStop = .disabled
                    self.save()
                }
            }
    }

    var stopTimeText: String {
        guard let date = autoStop.stopDate else { return "" }
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm"
        return fmt.string(from: date)
    }

    func clockText(hoursFromNow h: Int) -> String {
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm"
        return fmt.string(from: Date().addingTimeInterval(Double(h) * 3600))
    }

    // MARK: - 持久化
    private func documentsURL() -> URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
    }

    func save() {
        let data = try? JSONEncoder().encode(StateSnapshot(
            categories: categories,
            currentCategoryId: currentCategoryId,
            autoStop: autoStop,
            customHours: customHours
        ))
        UserDefaults.standard.set(data, forKey: saveKey)
    }

    private func loadOrSeed() {
        if let data = UserDefaults.standard.data(forKey: saveKey),
           let snap = try? JSONDecoder().decode(StateSnapshot.self, from: data) {
            categories = snap.categories
            currentCategoryId = snap.currentCategoryId
            autoStop = snap.autoStop
            customHours = snap.customHours
        }
        if categories.isEmpty {
            categories = Self.seedCategories()
            currentCategoryId = categories.first?.id
            // 设计稿默认展示「已设定 3 小时后停止」
            autoStop = AutoStopState(enabled: true, hours: 3,
                                     stopDate: Date().addingTimeInterval(3 * 3600))
            save()
        }
        if let cur = currentSong == nil ? currentCategory?.songs.first : currentSong {
            currentSong = cur
        }
        if autoStop.enabled && autoStop.stopDate == nil {
            autoStop = .disabled
        }
    }

    static func seedCategories() -> [Category] {
        // 数量与设计稿一致：12 / 8 / 5 / 3
        let deepFocus = [
            Song(title: "夜航星图", artist: "林屿", album: "Blue Hour", duration: 296),
            Song(title: "蓝色潮汐", artist: "远岸电台", duration: 222),
            Song(title: "无人接听", artist: "夏末信号", duration: 258),
            Song(title: "After Hours", artist: "Nola", duration: 236),
            Song(title: "灯火与海", artist: "林屿", duration: 302),
            Song(title: "静默频率", artist: "远岸电台", duration: 214),
            Song(title: "午夜漫游", artist: "夏末信号", duration: 268),
            Song(title: "潮湿的街", artist: "林屿", duration: 245),
            Song(title: "Polished", artist: "Nola", duration: 231),
            Song(title: "星光背面", artist: "远岸电台", duration: 256),
            Song(title: "慢速呼吸", artist: "夏末信号", duration: 209),
            Song(title: "末班地铁", artist: "林屿", duration: 287),
        ]
        let commute = [
            Song(title: "晨间列车", artist: "远岸电台", duration: 245),
            Song(title: "城市脉搏", artist: "Nola", duration: 198),
            Song(title: "站台北侧", artist: "林屿", duration: 224),
            Song(title: "Morning Bus", artist: "夏末信号", duration: 212),
            Song(title: "穿过人群", artist: "远岸电台", duration: 236),
            Song(title: "第一缕光", artist: "Nola", duration: 205),
            Song(title: "路口", artist: "林屿", duration: 198),
            Song(title: "八点整", artist: "夏末信号", duration: 221),
        ]
        let weekend = [
            Song(title: "Slow Morning", artist: "Nola", duration: 264),
            Song(title: "阳光碎片", artist: "夏末信号", duration: 228),
            Song(title: "咖啡与书", artist: "林屿", duration: 241),
            Song(title: "周日午后", artist: "远岸电台", duration: 255),
            Song(title: "晾衣绳", artist: "Nola", duration: 219),
        ]
        let unsorted = [
            Song(title: "未命名片段", artist: "未知", duration: 180),
            Song(title: "Demo 02", artist: "未知", duration: 156),
            Song(title: "草稿", artist: "未知", duration: 203),
        ]
        return [
            Category(name: "深夜专注", songs: deepFocus),
            Category(name: "通勤路上", songs: commute),
            Category(name: "周末清晨", songs: weekend),
            Category(name: "待整理", songs: unsorted),
        ]
    }
}

private struct StateSnapshot: Codable {
    var categories: [Category]
    var currentCategoryId: UUID?
    var autoStop: AutoStopState
    var customHours: Int
}
