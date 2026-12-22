//
//  AppState.swift
//  MusicPlayer
//
//  全局状态：分类、真实播放引擎、自动停止、局域网上传
//

import Foundation
import Combine
import AVFoundation
import CoreMedia
import UIKit

class AppState: ObservableObject {
    // 分类
    @Published var categories: [Category] = []
    @Published var currentCategoryId: UUID? = nil

    // 播放
    @Published var currentSong: Song?
    @Published var isPlaying: Bool = false
    @Published var progress: Double = 0          // 0...1
    @Published var playedSeconds: Double = 0
    @Published var durationSeconds: Double = 0
    @Published var volume: Double = 0.7
    @Published var isShuffle: Bool = false
    @Published var repeatMode: RepeatMode = .off

    // 自动停止
    @Published var autoStop: AutoStopState = .disabled
    @Published var customHours: Int = 3
    @Published var showAutoStop = false
    @Published var remainingSeconds: Int = 0

    // 局域网上传 / 标签栏
    @Published var showCategoryPickerForImport = false
    @Published var toastMessage: String = ""
    @Published var selectedTab: Int = 0

    // WebDAV
    @Published var webdavLoadingCategoryId: UUID? = nil
    @Published var webdavLoadProgress: Double = 0
    @Published var webdavError: String = ""
    /// 每个 WebDAV 分类最近一次连接/加载结果（UI 上直接可见）
    @Published var webdavMessages: [UUID: String] = [:]
    /// 封面缓存更新版本号，用于驱动 SwiftUI 刷新
    @Published var artworkVersion: Int = 0

    /// remoteURL -> 本地缓存文件路径
    var webdavCacheMap: [String: String] = [:]

    let lanServer = LANServer()

    // 音频引擎
    private var player: AVAudioPlayer?
    private var progressTimer: AnyCancellable?
    private var stopTimer: AnyCancellable?
    private var volumeObservation: NSKeyValueObservation?
    private var categoryGateSink: AnyCancellable?
    private var lanServerCancellable: AnyCancellable?
    private var artworkCache: [String: UIImage] = [:]
    private var pendingArtwork: [UUID: UIImage] = [:]
    private var missingArtwork: Set<UUID> = []

    private let saveKey = "music_player_state_v2"
    private let importedDir: URL = {
        let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("imported", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()
    private let artworkDir: URL = {
        let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("artwork", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    init() {
        setupAudioSession()
        loadOrSeed()
        setupProgressTimer()
        setupStopTimer()
        setupLANServer()
        setupCategoryGate()
        // LANServer 是独立的 ObservableObject，必须把它的变化转发给 AppState，
        // 否则上传页读不到 isRunning/isStarting 的更新，按钮看起来像卡住几分钟
        lanServerCancellable = lanServer.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
    }

    private func setupAudioSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true)
            // 实时监听手机物理音量键与系统音量变化，让界面音量始终与手机同步
            volumeObservation = session.observe(\.outputVolume, options: [.initial, .new]) { [weak self] sess, _ in
                DispatchQueue.main.async {
                    self?.volume = Double(sess.outputVolume)
                }
            }
        } catch {
            // 播放时系统会再次激活，此处仅做最佳努力
        }
    }

    // MARK: - 分类
    var currentCategory: Category? {
        categories.first { $0.id == currentCategoryId }
    }
    var hasEnteredCategory: Bool { currentCategory != nil }
    var currentSongs: [Song] { currentCategory?.songs ?? [] }
    var allSongs: [Song] { categories.flatMap { $0.songs } }

    func enterCategory(_ id: UUID) {
        currentCategoryId = id
        save()
    }

    func exitCategory() {
        currentCategoryId = nil
        save()
    }

    func addCategory(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        categories.append(Category(name: trimmed, source: .local))
        save()
    }

    /// 新建 WebDAV 分类（返回新建分类 id 与连接结果，带超时看门狗保证一定有反馈）
    func addWebDAVCategory(name: String, config: WebDAVConfig,
                           completion: @escaping (Bool, UUID?, String) -> Void) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            completion(false, nil, "分类名称不能为空")
            return
        }
        let lock = NSLock()
        var finished = false
        let finish: (Bool, UUID?, String) -> Void = { ok, cid, msg in
            lock.lock()
            if finished { lock.unlock(); return }
            finished = true
            lock.unlock()
            completion(ok, cid, msg)
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 12) {
            finish(false, nil, "连接超时（12 秒），请检查主机地址、端口与网络")
        }

        WebDAVService.testConnection(config: config) { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else {
                    finish(false, nil, "页面已关闭，请重试")
                    return
                }
                switch result {
                case .success:
                    let cat = Category(name: trimmed, source: .webdav, webdav: config)
                    self.categories.append(cat)
                    self.save()
                    self.webdavMessages[cat.id] = "连接成功，正在加载目录音频…"
                    finish(true, cat.id, "连接成功，正在加载目录音频…")
                    self.loadWebDAVCategory(cat.id)
                case .failure(let err):
                    finish(false, nil, err.localizedDescription)
                }
            }
        }
    }

    /// 修改分类名称（本地 / WebDAV 通用）
    func updateCategory(id: UUID, name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let idx = categories.firstIndex(where: { $0.id == id }) else { return }
        categories[idx].name = trimmed
        save()
    }

    /// 修改 WebDAV 分类配置：先测试连接，成功后保存并重新加载目录音频
    func updateWebDAVCategory(id: UUID, name: String, config: WebDAVConfig,
                              completion: @escaping (Bool, String) -> Void) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            completion(false, "分类名称不能为空")
            return
        }
        let lock = NSLock()
        var finished = false
        let finish: (Bool, String) -> Void = { ok, msg in
            lock.lock()
            if finished { lock.unlock(); return }
            finished = true
            lock.unlock()
            completion(ok, msg)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 12) {
            finish(false, "连接超时（12 秒），请检查主机地址、端口与网络")
        }
        WebDAVService.testConnection(config: config) { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else {
                    finish(false, "页面已关闭，请重试")
                    return
                }
                switch result {
                case .success:
                    guard let idx = self.categories.firstIndex(where: { $0.id == id }) else {
                        finish(false, "分类不存在")
                        return
                    }
                    self.categories[idx].name = trimmed
                    self.categories[idx].webdav = config
                    self.save()
                    self.webdavMessages[id] = "保存成功，正在重新加载目录音频…"
                    finish(true, "保存成功，正在重新加载目录音频…")
                    self.loadWebDAVCategory(id)
                case .failure(let err):
                    self.webdavMessages[id] = "连接失败：\(err.localizedDescription)"
                    finish(false, err.localizedDescription)
                }
            }
        }
    }

    /// 重新测试并加载某个 WebDAV 分类
    func reloadWebDAVCategory(_ id: UUID) {
        loadWebDAVCategory(id)
    }

    /// 加载 WebDAV 目录下的音频文件到分类
    func loadWebDAVCategory(_ id: UUID) {
        guard let cat = categories.first(where: { $0.id == id }),
              cat.source == .webdav, let config = cat.webdav else { return }
        webdavLoadingCategoryId = id
        webdavLoadProgress = 0
        webdavError = ""
        webdavMessages[id] = "正在连接 WebDAV 并扫描目录…"

        WebDAVService.listAudioFiles(config: config) { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.webdavLoadingCategoryId = nil
                switch result {
                case .failure(let err):
                    self.webdavError = err.localizedDescription
                    self.webdavMessages[id] = "加载失败：\(err.localizedDescription)"
                    self.toastMessage = "WebDAV 加载失败：\(err.localizedDescription)"
                case .success(let items):
                    guard let idx = self.categories.firstIndex(where: { $0.id == id }) else { return }
                    // 用远端 URL 作为唯一标识，避免重复加载
                    let existing = Set(self.categories[idx].songs.compactMap { $0.remoteURL })
                    var newSongs: [Song] = []
                    for item in items {
                        let urlString = WebDAVService.remoteURLString(for: item, config: config)
                        if existing.contains(urlString) { continue }
                        let name = (item.name as NSString).deletingPathExtension
                        let song = Song(
                            title: name,
                            artist: "WebDAV",
                            album: cat.name,
                            duration: 0,
                            quality: "WebDAV · 网络音频",
                            remoteURL: urlString
                        )
                        newSongs.append(song)
                    }
                    self.categories[idx].songs = newSongs
                    self.save()
                    self.webdavMessages[id] = "连接成功 · 找到 \(newSongs.count) 首音频"
                    self.toastMessage = "已加载 \(newSongs.count) 首网络音频"
                }
            }
        }
    }

    /// 删除分类：仅当分类下没有音乐时允许
    func deleteCategory(_ id: UUID) -> Bool {
        guard let cat = categories.first(where: { $0.id == id }) else { return false }
        if !cat.songs.isEmpty {
            toastMessage = "「\(cat.name)」下还有 \(cat.songs.count) 首音乐，请先删除音乐"
            return false
        }
        categories.removeAll { $0.id == id }
        if currentCategoryId == id { currentCategoryId = nil }
        save()
        return true
    }

    /// 从分类中删除选中的歌曲（同时删除本地文件与封面）
    func deleteSongs(_ ids: Set<UUID>, in categoryId: UUID) {
        guard let idx = categories.firstIndex(where: { $0.id == categoryId }) else { return }
        let toRemove = categories[idx].songs.filter { ids.contains($0.id) }
        for song in toRemove {
            removeFiles(for: song)
            if currentSong?.id == song.id { stopPlayback() }
        }
        categories[idx].songs.removeAll { ids.contains($0.id) }
        save()
    }

    func addSongs(_ songs: [Song], to categoryId: UUID) {
        guard let idx = categories.firstIndex(where: { $0.id == categoryId }) else { return }
        categories[idx].songs.append(contentsOf: songs)
        save()
    }

    // MARK: - 导入文件（本地选择 / 局域网上传）
    func importFiles(_ urls: [URL], to categoryId: UUID) {
        guard !urls.isEmpty else { return }
        var newSongs: [Song] = []
        for url in urls {
            if let song = importOne(url: url) { newSongs.append(song) }
        }
        if !newSongs.isEmpty {
            addSongs(newSongs, to: categoryId)
            toastMessage = "已导入 \(newSongs.count) 首音乐"
        }
    }

    /// 局域网上传回调：把已写到 Documents 根目录的文件纳入当前分类
    func handleLANUpload(fileURL: URL) {
        guard let cid = currentCategoryId else {
            try? FileManager.default.removeItem(at: fileURL)
            toastMessage = "请先创建并进入一个分类"
            return
        }
        if let song = importOne(url: fileURL) {
            addSongs([song], to: cid)
            toastMessage = "已导入「\(song.title)」到「\(currentCategory?.name ?? "")」"
        } else {
            try? FileManager.default.removeItem(at: fileURL)
        }
    }

    private func importOne(url: URL) -> Song? {
        let ext = url.pathExtension.lowercased()
        guard ["mp3", "m4a", "aac", "wav", "flac", "mp4"].contains(ext) else { return nil }

        let uniqueName = "\(UUID().uuidString).\(ext)"
        let dest = importedDir.appendingPathComponent(uniqueName)
        do {
            if url.path.hasPrefix(importedDir.path) {
                // 已在导入目录
            } else {
                if FileManager.default.fileExists(atPath: dest.path) {
                    try FileManager.default.removeItem(at: dest)
                }
                try FileManager.default.copyItem(at: url, to: dest)
            }
        } catch {
            return nil
        }

        // 读取真实元数据（时长 / 标题 / 歌手 / 封面）
        var title = url.deletingPathExtension().lastPathComponent
        var artist = "未知艺术家"
        var duration: Double = 0
        var artworkFile: String? = nil
        let asset = AVAsset(url: dest)
        duration = CMTimeGetSeconds(asset.duration)
        if duration.isNaN || duration < 0 { duration = 0 }

        for item in asset.metadata {
            if item.commonKey == .commonKeyTitle, let v = item.value as? String, !v.isEmpty {
                title = v
            } else if item.commonKey == .commonKeyArtist, let v = item.value as? String, !v.isEmpty {
                artist = v
            }
        }
        if let img = artworkImage(from: asset), let jpg = img.jpegData(compressionQuality: 0.85) {
            let artName = "\(UUID().uuidString).jpg"
            if (try? jpg.write(to: artworkDir.appendingPathComponent(artName))) != nil {
                artworkFile = artName
                artworkCache[artName] = img
            }
        }

        let quality = qualityText(for: ext)
        return Song(title: title, artist: artist, album: "本地音乐",
                    duration: duration, quality: quality,
                    fileName: uniqueName, artworkFile: artworkFile)
    }

    private func qualityText(for ext: String) -> String {
        switch ext {
        case "flac": return "FLAC · 无损"
        case "wav": return "WAV · 无损"
        case "m4a", "aac": return "AAC · 320kbps"
        default: return "MP3 · 320kbps"
        }
    }

    private func removeFiles(for song: Song) {
        if let f = song.fileName { try? FileManager.default.removeItem(at: importedDir.appendingPathComponent(f)) }
        if let a = song.artworkFile {
            try? FileManager.default.removeItem(at: artworkDir.appendingPathComponent(a))
            artworkCache[a] = nil
        }
    }

    // MARK: - 封面
    /// 从音频文件元数据中读取内嵌封面（兼容 Data / NSData）
    private func artworkImage(from asset: AVAsset) -> UIImage? {
        for item in asset.metadata where item.commonKey == .commonKeyArtwork {
            var img: UIImage?
            if let data = item.value as? Data { img = UIImage(data: data) }
            else if let data = item.value as? NSData { img = UIImage(data: data as Data) }
            if let img = img { return img }
        }
        return nil
    }

    func artwork(for song: Song) -> UIImage? {
        if let pending = pendingArtwork[song.id] { return pending }
        if missingArtwork.contains(song.id) { return nil }
        if let f = song.artworkFile {
            if let cached = artworkCache[f] { return cached }
            if let data = try? Data(contentsOf: artworkDir.appendingPathComponent(f)),
               let img = UIImage(data: data) {
                artworkCache[f] = img
                return img
            }
        }

        // 旧数据没有封面字段、或封面缓存丢失时，直接从音频文件实时提取内嵌封面
        var localURL: URL?
        if let name = song.fileName {
            let url = importedDir.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: url.path) { localURL = url }
        }
        if localURL == nil, let remote = song.remoteURL,
           let cached = webdavCacheMap[remote], FileManager.default.fileExists(atPath: cached) {
            localURL = URL(fileURLWithPath: cached)
        }
        guard let url = localURL else {
            missingArtwork.insert(song.id)
            return nil
        }
        guard let img = artworkImage(from: AVAsset(url: url)) else {
            missingArtwork.insert(song.id)
            return nil
        }
        pendingArtwork[song.id] = img

        // 固化到磁盘缓存，避免每次进页面都重新解析
        let artName = "\(UUID().uuidString).jpg"
        if let jpg = img.jpegData(compressionQuality: 0.85),
           (try? jpg.write(to: artworkDir.appendingPathComponent(artName))) != nil {
            artworkCache[artName] = img
            let songID = song.id
            // 延迟回写，避免在 SwiftUI 视图更新期间修改 @Published 状态
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                for i in self.categories.indices {
                    if let j = self.categories[i].songs.firstIndex(where: { $0.id == songID }) {
                        self.categories[i].songs[j].artworkFile = artName
                        break
                    }
                }
                self.pendingArtwork[songID] = nil
                self.save()
                self.artworkVersion += 1
            }
        }
        return img
    }

    // MARK: - 播放
    func play(_ song: Song) {
        currentSong = song
        playedSeconds = 0
        progress = 0
        durationSeconds = song.duration
        isPlaying = true

        if let remote = song.remoteURL, let config = webdavConfig(for: song) {
            // WebDAV 网络音频：优先用已缓存文件，否则下载
            if let cached = webdavCacheMap[remote], FileManager.default.fileExists(atPath: cached) {
                playLocalFile(URL(fileURLWithPath: cached), fallbackDuration: song.duration)
            } else {
                player = nil
                webdavLoadProgress = 0
                toastMessage = "正在加载网络音频…"
                let item = WebDAVItem(name: (remote as NSString).lastPathComponent,
                                      href: remote, size: 0, isDirectory: false)
                WebDAVService.download(item: item, config: config,
                                       progress: { [weak self] p in
                                           DispatchQueue.main.async { self?.webdavLoadProgress = p }
                                       },
                                       completion: { [weak self] result in
                                           DispatchQueue.main.async {
                                               guard let self = self else { return }
                                               // 只处理仍是当前歌曲的请求
                                               guard self.currentSong?.id == song.id else { return }
                                               switch result {
                                               case .success(let localURL):
                                                   self.webdavCacheMap[remote] = localURL.path
                                                   self.playLocalFile(localURL, fallbackDuration: song.duration)
                                               case .failure(let err):
                                                   self.isPlaying = false
                                                   self.toastMessage = "加载失败：\(err.localizedDescription)"
                                               }
                                           }
                                       })
            }
            return
        }

        if let name = song.fileName {
            let url = importedDir.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: url.path) {
                playLocalFile(url, fallbackDuration: song.duration)
            } else {
                player = nil
                toastMessage = "文件不存在，可能已被删除"
            }
        } else {
            player = nil
        }
    }

    private func playLocalFile(_ url: URL, fallbackDuration: Double) {
        do {
            let p = try AVAudioPlayer(contentsOf: url)
            // 音量完全交由系统音量（MPVolumeView / 物理音量键）控制，避免二次衰减导致调节无效
            p.volume = 1.0
            p.prepareToPlay()
            p.play()
            player = p
            durationSeconds = p.duration > 0 ? p.duration : fallbackDuration
        } catch {
            player = nil
            toastMessage = "无法播放该文件：\(error.localizedDescription)"
        }
    }

    /// 找到某首歌所属的 WebDAV 分类配置
    private func webdavConfig(for song: Song) -> WebDAVConfig? {
        for cat in categories where cat.source == .webdav {
            if cat.songs.contains(where: { $0.id == song.id }) {
                return cat.webdav
            }
        }
        return nil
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

    func stopPlayback() {
        player?.stop()
        player = nil
        isPlaying = false
        playedSeconds = 0
        progress = 0
        currentSong = nil
    }

    func playNext(auto: Bool = false) {
        let songs = allSongs
        guard !songs.isEmpty else { return }
        guard let cur = currentSong else { play(songs[0]); return }

        if repeatMode == .one && auto {
            play(cur)
            return
        }

        let idx = songs.firstIndex { $0.id == cur.id } ?? 0
        if isShuffle {
            var pool = songs.filter { $0.id != cur.id }
            let next = pool.isEmpty ? cur : pool.randomElement()!
            play(next)
            return
        }

        if idx + 1 < songs.count {
            play(songs[idx + 1])
        } else if repeatMode == .all {
            play(songs[0])
        } else if auto {
            // 播放到底，停止
            player?.stop()
            isPlaying = false
            playedSeconds = 0
            progress = 0
        } else {
            play(songs[0])
        }
    }

    func playPrevious() {
        let songs = allSongs
        guard !songs.isEmpty, let cur = currentSong else { return }
        let idx = songs.firstIndex { $0.id == cur.id } ?? 0
        play(songs[(idx - 1 + songs.count) % songs.count])
    }

    func toggleShuffle() { isShuffle.toggle(); save() }

    func cycleRepeat() {
        switch repeatMode {
        case .off: repeatMode = .all
        case .all: repeatMode = .one
        case .one: repeatMode = .off
        }
        save()
    }

    /// 统一播放模式（随机与循环合并后的状态）
    var playMode: PlayMode {
        get {
            if isShuffle { return .shuffle }
            switch repeatMode {
            case .off: return .sequential
            case .all: return .loopAll
            case .one: return .loopOne
            }
        }
        set {
            switch newValue {
            case .sequential: isShuffle = false; repeatMode = .off
            case .shuffle: isShuffle = true; repeatMode = .off
            case .loopAll: isShuffle = false; repeatMode = .all
            case .loopOne: isShuffle = false; repeatMode = .one
            }
        }
    }

    /// 点击右侧模式按钮：顺序 → 随机 → 列表循环 → 单曲循环
    func cyclePlayMode() {
        let next: PlayMode
        switch playMode {
        case .sequential: next = .shuffle
        case .shuffle: next = .loopAll
        case .loopAll: next = .loopOne
        case .loopOne: next = .sequential
        }
        playMode = next
        toastMessage = "播放模式：\(next.title)"
        save()
    }

    func seek(to value: Double) {
        progress = value
        let dur = durationSeconds > 0 ? durationSeconds : (currentSong?.duration ?? 0)
        playedSeconds = value * dur
        if let p = player, dur > 0 {
            p.currentTime = value * dur
        }
    }

    func setVolume(_ value: Double) {
        volume = min(1, max(0, value))
        player?.volume = Float(volume)
        save()
    }

    private func setupProgressTimer() {
        progressTimer = Timer.publish(every: 0.5, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                guard let self = self, self.isPlaying else { return }
                if let p = self.player {
                    self.playedSeconds = p.currentTime
                    self.durationSeconds = p.duration
                    self.progress = p.duration > 0 ? p.currentTime / p.duration : 0
                    if !p.isPlaying && p.currentTime > 0 {
                        // 自然播放结束
                        self.playNext(auto: true)
                    }
                } else {
                    // 无真实音频：按计时推进
                    self.playedSeconds += 0.5
                    if self.durationSeconds > 0 {
                        self.progress = self.playedSeconds / self.durationSeconds
                    }
                    if self.playedSeconds >= self.durationSeconds && self.durationSeconds > 0 {
                        self.playNext(auto: true)
                    }
                }
            }
    }

    // MARK: - 自动停止
    func applyAutoStop(hours: Int) {
        let date = Date().addingTimeInterval(Double(hours) * 3600)
        autoStop = AutoStopState(enabled: true, hours: hours, stopDate: date)
        customHours = hours
        remainingSeconds = hours * 3600
        save()
    }

    func cancelAutoStop() {
        autoStop = .disabled
        remainingSeconds = 0
        save()
    }

    private func setupStopTimer() {
        stopTimer = Timer.publish(every: 1, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                guard let self = self, self.autoStop.enabled, let date = self.autoStop.stopDate else { return }
                let remain = Int(date.timeIntervalSinceNow)
                self.remainingSeconds = max(0, remain)
                if remain <= 0 {
                    self.player?.pause()
                    self.isPlaying = false
                    self.autoStop = .disabled
                    self.remainingSeconds = 0
                    self.toastMessage = "已到设定时间，播放已暂停"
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

    // MARK: - 局域网服务
    private func setupLANServer() {
        lanServer.onFileUploaded = { [weak self] url in
            DispatchQueue.main.async {
                self?.handleLANUpload(fileURL: url)
            }
        }
    }

    /// 只有已创建并选中分类时才允许局域网上传；分类消失时自动停止服务
    private func setupCategoryGate() {
        syncLANUploadGate()
        categoryGateSink = Publishers.CombineLatest($categories, $currentCategoryId)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _, _ in
                self?.syncLANUploadGate()
            }
    }

    private func syncLANUploadGate() {
        let cid = currentCategoryId
        let valid = cid != nil && categories.contains { $0.id == cid }
        lanServer.uploadEnabled = valid
        if !valid && (lanServer.isRunning || lanServer.isStarting) {
            lanServer.stop()
        }
    }

    // MARK: - 持久化
    private func save() {
        let data = try? JSONEncoder().encode(StateSnapshot(
            categories: categories,
            currentCategoryId: currentCategoryId,
            autoStop: autoStop,
            customHours: customHours,
            volume: volume,
            isShuffle: isShuffle,
            repeatMode: repeatMode,
            webdavCacheMap: webdavCacheMap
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
            // 音量以手机系统音量为唯一来源，不用存档覆盖
            volume = Double(AVAudioSession.sharedInstance().outputVolume)
            isShuffle = snap.isShuffle
            repeatMode = snap.repeatMode
            webdavCacheMap = snap.webdavCacheMap
        }
        // 不再初始化任何虚假分类 / 歌曲
        if autoStop.enabled, let date = autoStop.stopDate {
            remainingSeconds = max(0, Int(date.timeIntervalSinceNow))
        } else {
            autoStop = .disabled
        }
    }
}

private struct StateSnapshot: Codable {
    var categories: [Category]
    var currentCategoryId: UUID?
    var autoStop: AutoStopState
    var customHours: Int
    var volume: Double
    var isShuffle: Bool
    var repeatMode: RepeatMode
    var webdavCacheMap: [String: String]

    enum CodingKeys: String, CodingKey {
        case categories, currentCategoryId, autoStop, customHours, volume, isShuffle, repeatMode, webdavCacheMap
    }

    init(categories: [Category], currentCategoryId: UUID?, autoStop: AutoStopState,
         customHours: Int, volume: Double, isShuffle: Bool, repeatMode: RepeatMode,
         webdavCacheMap: [String: String]) {
        self.categories = categories
        self.currentCategoryId = currentCategoryId
        self.autoStop = autoStop
        self.customHours = customHours
        self.volume = volume
        self.isShuffle = isShuffle
        self.repeatMode = repeatMode
        self.webdavCacheMap = webdavCacheMap
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        categories = (try? c.decode([Category].self, forKey: .categories)) ?? []
        currentCategoryId = try? c.decode(UUID.self, forKey: .currentCategoryId)
        autoStop = (try? c.decode(AutoStopState.self, forKey: .autoStop)) ?? .disabled
        customHours = (try? c.decode(Int.self, forKey: .customHours)) ?? 3
        volume = (try? c.decode(Double.self, forKey: .volume)) ?? 0.7
        isShuffle = (try? c.decode(Bool.self, forKey: .isShuffle)) ?? false
        repeatMode = (try? c.decode(RepeatMode.self, forKey: .repeatMode)) ?? .off
        webdavCacheMap = (try? c.decode([String: String].self, forKey: .webdavCacheMap)) ?? [:]
    }
}
