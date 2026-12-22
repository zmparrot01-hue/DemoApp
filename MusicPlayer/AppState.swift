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
import MediaPlayer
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
    /// 当前打开的媒体列表分类（由媒体分类页的 sheet 使用）
    @Published var enteredCategoryId: UUID? = nil
    /// 播放来源分类：从哪个分类的媒体列表点了播放，返回时回到该列表
    @Published var playbackSourceCategoryId: UUID? = nil
    /// 当前播放队列：进入分类列表点播时固化的「按当前排序方式排序后」的列表。
    /// 下一部/上一部严格按此顺序跳转，与用户看到的列表顺序一致。
    @Published var playbackQueue: [Song] = []

    // WebDAV / SMB 网络资源库
    @Published var webdavLoadingCategoryId: UUID? = nil
    @Published var webdavLoadProgress: Double = 0
    /// 网络视频/音频下载实时速度（字节/秒），0 表示未下载
    @Published var mediaDownloadSpeed: Double = 0
    @Published var mediaDownloadedBytes: Int64 = 0
    @Published var webdavError: String = ""
    /// 每个网络分类最近一次连接/加载结果（UI 上直接可见）
    @Published var webdavMessages: [UUID: String] = [:]
    /// 封面缓存更新版本号，用于驱动 SwiftUI 刷新
    @Published var artworkVersion: Int = 0
    /// 网络目录浏览：每个分类当前所在的子目录栈 / 该目录原始条目（含文件夹）
    @Published var webdavPathStacks: [UUID: [String]] = [:]
    @Published var webdavFolderItems: [UUID: [WebDAVItem]] = [:]
    /// WebDAV 每个分类的目录 URL 栈：栈底是分类配置的根目录，进入子目录时压入服务器 href 解析出的真实 URL。
    /// 子目录导航完全基于这些真实 URL，不再用「目录名拼回 base.path」的方式，彻底避免不同服务器 href 结构导致的 404
    private var webdavDirectoryURLStacks: [UUID: [URL]] = [:]

    /// remoteURL -> 本地缓存文件路径（WebDAV 与 SMB 共用）
    var webdavCacheMap: [String: String] = [:]

    // 播放引擎：音频与视频统一使用 FSPlayer 内核
    @Published var videoEngine: VideoPlayerEngine? = nil
    @Published var showVideoPlayer: Bool = false
    @Published var videoMediaTitle: String = ""
    /// 音频播放时 FSPlayer 的隐藏渲染宿主（纯音频无画面，但仍需一个 UIView 承载播放器）
    private var audioRenderHost: UIView?

    let lanServer = LANServer()

    // 兼容旧代码保留；实际播放已统一走 FSPlayer 引擎
    private var player: AVAudioPlayer?
    private var progressTimer: AnyCancellable?
    private var stopTimer: AnyCancellable?
    private var volumeObservation: NSKeyValueObservation?
    private var categoryGateSink: AnyCancellable?
    private var lanServerCancellable: AnyCancellable?
    private var remoteTargets: [Any] = []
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
        setupRemoteCommands()
        setupAudioInterruptions()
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

    // MARK: - 后台播放 / 系统媒体控件（灵动岛、锁屏、控制中心）
    private func setupRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        let play = center.playCommand.addTarget { [weak self] _ in
            guard let self = self, self.currentSong != nil, !self.isPlaying else { return .commandFailed }
            self.togglePlay()
            return .success
        }
        remoteTargets.append(play)
        let pause = center.pauseCommand.addTarget { [weak self] _ in
            guard let self = self, self.isPlaying else { return .commandFailed }
            self.togglePlay()
            return .success
        }
        remoteTargets.append(pause)
        let toggle = center.togglePlayPauseCommand.addTarget { [weak self] _ in
            guard let self = self, self.currentSong != nil else { return .commandFailed }
            self.togglePlay()
            return .success
        }
        remoteTargets.append(toggle)
        let next = center.nextTrackCommand.addTarget { [weak self] _ in
            guard let self = self, self.currentSong != nil else { return .commandFailed }
            self.playNext()
            return .success
        }
        remoteTargets.append(next)
        let prev = center.previousTrackCommand.addTarget { [weak self] _ in
            guard let self = self, self.currentSong != nil else { return .commandFailed }
            self.playPrevious()
            return .success
        }
        remoteTargets.append(prev)
        let seek = center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let self = self,
                  let e = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let dur = self.durationSeconds > 0 ? self.durationSeconds : (self.currentSong?.duration ?? 0)
            self.seek(to: dur > 0 ? e.positionTime / dur : 0)
            return .success
        }
        remoteTargets.append(seek)
    }

    /// 中断（来电等）结束后自动恢复播放；切后台时重新激活音频会话并刷新媒体信息
    private func setupAudioInterruptions() {
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let self = self,
                  let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            switch type {
            case .began:
                self.player?.pause()
                if let engine = self.videoEngine, engine.isPlaying { engine.togglePlay() }
            case .ended:
                if self.isPlaying {
                    try? AVAudioSession.sharedInstance().setActive(
                        true, options: .notifyOthersOnDeactivation
                    )
                    if let engine = self.videoEngine, !engine.isPlaying { engine.togglePlay() }
                    else { self.player?.play() }
                }
            }
        }
        NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
        ) { [weak self] _ in
            try? AVAudioSession.sharedInstance().setActive(true)
            self?.updateNowPlayingInfo()
        }
    }

    /// 写入系统 Now Playing 信息：锁屏与灵动岛显示封面/标题，并被远程控制指令读取
    private func updateNowPlayingInfo() {
        guard let song = currentSong else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        let dur = durationSeconds > 0 ? durationSeconds : song.duration
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: song.title,
            MPMediaItemPropertyArtist: song.artist,
            MPMediaItemPropertyAlbumTitle: song.album,
            MPMediaItemPropertyPlaybackDuration: dur,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: playedSeconds,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
        if let art = artwork(for: song) {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: art.size) { _ in art }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    // MARK: - 分类
    var currentCategory: Category? {
        categories.first { $0.id == currentCategoryId }
    }
    var hasEnteredCategory: Bool { currentCategory != nil }
    /// 只有本地分类才能作为上传目标（WebDAV 分类无法上传，故不纳入导入流程）
    var hasImportableCategory: Bool {
        guard let cid = currentCategoryId else { return false }
        return categories.contains { $0.id == cid && $0.source == .local }
    }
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

    /// 新建 SMB 分类（返回新建分类 id 与连接结果，带超时看门狗）
    func addSMBCategory(name: String, config: SMBConfig,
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
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) {
            finish(false, nil, "连接超时（15 秒），请检查主机、共享名与网络")
        }
        SMBApiService.testConnection(config: config) { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else {
                    finish(false, nil, "页面已关闭，请重试")
                    return
                }
                switch result {
                case .success:
                    let cat = Category(name: trimmed, source: .smb, smb: config)
                    self.categories.append(cat)
                    self.save()
                    self.webdavMessages[cat.id] = "连接成功，正在加载目录…"
                    finish(true, cat.id, "连接成功，正在加载目录…")
                    self.loadSMBCategory(cat.id)
                case .failure(let err):
                    finish(false, nil, err.localizedDescription)
                }
            }
        }
    }

    /// 修改 SMB 分类配置
    func updateSMBCategory(id: UUID, name: String, config: SMBConfig,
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
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) {
            finish(false, "连接超时（15 秒），请检查主机、共享名与网络")
        }
        SMBApiService.testConnection(config: config) { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { finish(false, "页面已关闭"); return }
                switch result {
                case .success:
                    guard let idx = self.categories.firstIndex(where: { $0.id == id }) else {
                        finish(false, "分类不存在")
                        return
                    }
                    self.categories[idx].name = trimmed
                    self.categories[idx].smb = config
                    self.webdavPathStacks[id] = nil
                    self.save()
                    self.webdavMessages[id] = "保存成功，正在重新加载目录…"
                    finish(true, "保存成功，正在重新加载目录…")
                    self.loadSMBCategory(id)
                case .failure(let err):
                    self.webdavMessages[id] = "连接失败：\(err.localizedDescription)"
                    finish(false, err.localizedDescription)
                }
            }
        }
    }

    /// 修改分类名称（本地 / WebDAV / SMB 通用）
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
                    // 配置已变：清空旧的目录栈，从新配置根目录重新浏览
                    self.webdavDirectoryURLStacks[id] = nil
                    self.webdavPathStacks[id] = nil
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

    /// 重新测试并加载某个网络分类（WebDAV / SMB）
    func reloadWebDAVCategory(_ id: UUID) {
        guard let cat = categories.first(where: { $0.id == id }) else { return }
        if cat.source == .smb { loadSMBCategory(id) }
        else { loadWebDAVCategory(id) }
    }

    /// SMB 当前所在目录（基础路径 + 已进入子目录）
    private func smbConfigAtCurrentPath(_ id: UUID, base: SMBConfig) -> SMBConfig {
        var cfg = base
        let stack = webdavPathStacks[id] ?? []
        guard !stack.isEmpty else { return cfg }
        // SMB 路径分隔符为反斜杠 \（与 WebDAV 的 / 不同）
        var p = cfg.path.replacingOccurrences(of: "/", with: "\\")
        if !p.hasSuffix("\\") { p += "\\" }
        cfg.path = p + stack.joined(separator: "\\")
        return cfg
    }

    /// 加载当前 SMB 目录（音视频作为媒体项，文件夹单独展示供进入）
    func loadSMBCategory(_ id: UUID) {
        guard let cat = categories.first(where: { $0.id == id }),
              cat.source == .smb, let baseConfig = cat.smb else { return }
        let stack = webdavPathStacks[id] ?? []
        let baseConfigAtPath = smbConfigAtCurrentPath(id, base: baseConfig)
        let listPath = stack.isEmpty ? baseConfigAtPath.normalizedPath : baseConfigAtPath.normalizedPath

        webdavLoadingCategoryId = id
        webdavLoadProgress = 0
        webdavError = ""
        webdavMessages[id] = "正在连接 SMB 并扫描目录…"

        SMBApiService.listItems(config: baseConfigAtPath, path: listPath) { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.webdavLoadingCategoryId = nil
                switch result {
                case .failure(let err):
                    self.webdavError = err.localizedDescription
                    self.webdavMessages[id] = "加载失败：\(err.localizedDescription)"
                    self.toastMessage = "SMB 加载失败：\(err.localizedDescription)"
                case .success(let items):
                    guard let idx = self.categories.firstIndex(where: { $0.id == id }) else { return }
                    self.webdavFolderItems[id] = items
                    let mediaItems = items.filter { !$0.isDirectory }
                    let existing = Set(self.categories[idx].songs.compactMap { $0.remoteURL })
                    var newSongs: [Song] = []
                    for item in mediaItems {
                        let urlString = baseConfigAtPath.remoteURLString(for: item.href)
                        if existing.contains(urlString) { continue }
                        let name = (item.name as NSString).deletingPathExtension
                        let isVideo = Song.isVideoFile(item.name)
                        let song = Song(
                            title: name,
                            artist: "SMB",
                            album: cat.name,
                            duration: 0,
                            quality: isVideo ? "SMB · 网络视频" : "SMB · 网络音频",
                            remoteURL: urlString,
                            isVideo: isVideo,
                            sourceType: "smb",
                            fileDate: item.modifiedDate
                        )
                        newSongs.append(song)
                    }
                    self.categories[idx].songs = newSongs
                    self.save()
                    let folderCount = items.count - mediaItems.count
                    self.webdavMessages[id] = "连接成功 · \(newSongs.count) 个媒体 / \(folderCount) 个文件夹"
                    self.toastMessage = "已加载 \(newSongs.count) 个网络媒体"
                }
            }
        }
    }

    /// 当前 WebDAV 分类正在浏览的目录 URL（栈底为根目录，栈顶为当前目录）
    private func webdavCurrentURL(_ id: UUID, base: WebDAVConfig) -> URL? {
        if let url = webdavDirectoryURLStacks[id]?.last { return url }
        return WebDAVService.makeURL(base)
    }

    /// 加载当前 WebDAV 目录（音频/视频作为媒体项，文件夹单独展示供进入）
    func loadWebDAVCategory(_ id: UUID) {
        guard let cat = categories.first(where: { $0.id == id }),
              cat.source == .webdav, let baseConfig = cat.webdav else { return }
        guard let dirURL = webdavCurrentURL(id, base: baseConfig) else { return }
        webdavLoadingCategoryId = id
        webdavLoadProgress = 0
        webdavError = ""
        webdavMessages[id] = "正在连接 WebDAV 并扫描目录…"

        WebDAVService.listItems(at: dirURL, config: baseConfig) { [weak self] result in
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
                    self.webdavFolderItems[id] = items
                    // 用户要求：进入目录后不按类型过滤，所有文件都直接显示出来，
                    // 点击播放时再根据视频/音频扩展名分流。这里把所有非目录条目都转成 Song。
                    let fileItems = items.filter { !$0.isDirectory }
                    var newSongs: [Song] = []
                    for item in fileItems {
                        // 用解析阶段固化的绝对 URL，全程不再二次拼路径
                        let urlString = item.absoluteURL.isEmpty
                            ? (WebDAVService.absoluteURL(from: item.href, base: dirURL)?.absoluteString ?? item.href)
                            : item.absoluteURL
                        let name = (item.name as NSString).deletingPathExtension
                        let isVideo = Song.isVideoFile(item.name)
                        let song = Song(
                            title: name,
                            artist: "WebDAV",
                            album: cat.name,
                            duration: 0,
                            quality: isVideo ? "WebDAV · 网络视频" : (Song.isMediaFile(item.name) ? "WebDAV · 网络音频" : "WebDAV · 文件"),
                            remoteURL: urlString,
                            isVideo: isVideo,
                            sourceType: "webdav",
                            fileDate: item.modifiedDate
                        )
                        newSongs.append(song)
                    }
                    self.categories[idx].songs = newSongs
                    self.save()
                    let folderCount = items.filter { $0.isDirectory }.count
                    let videoCount = newSongs.filter { $0.isVideo }.count
                    self.webdavMessages[id] = "连接成功 · \(newSongs.count) 个文件（含 \(videoCount) 视频）/ \(folderCount) 个文件夹"
                    self.toastMessage = "已加载 \(newSongs.count) 个网络文件"
                }
            }
        }
    }

    /// 从「媒体分类」主页点击分类卡片进入：网络分类一律从配置根目录重新浏览。
    /// 关键：必须清空该分类的历史导航栈，否则从子目录返回/dismiss 后再进入时，
    /// 旧目录名会残留，导致路径不断累加（如「电影电视/交锋/心意」）。
    func openCategory(_ id: UUID) {
        if let cat = categories.first(where: { $0.id == id }),
           cat.source == .webdav || cat.source == .smb {
            webdavPathStacks[id] = nil
            webdavDirectoryURLStacks[id] = nil
            webdavFolderItems[id] = nil
            webdavError = ""
        }
        enteredCategoryId = id
    }

    /// 关闭媒体列表时清空该网络分类的导航栈，下次进入从根目录开始
    func closeCategory(_ id: UUID) {
        webdavPathStacks[id] = nil
        webdavDirectoryURLStacks[id] = nil
        webdavFolderItems[id] = nil
    }

    /// 是否在 WebDAV/SMB 子目录（栈顶非根）
    func webdavInSubfolder(_ id: UUID) -> Bool {
        !(webdavPathStacks[id]?.isEmpty ?? true)
    }

    /// 进入 WebDAV 子文件夹：直接用服务器返回的 href 在解析阶段固化的绝对 URL 压栈。
    /// 绝不再用「base + 目录名」二次拼接 —— 那是多级目录路径错乱的根源。
    func enterWebDAVFolder(_ id: UUID, item: WebDAVItem) {
        guard item.isDirectory else { return }
        guard let cat = categories.first(where: { $0.id == id }) else { return }
        // SMB：目录名压入路径栈，由 smbConfigAtCurrentPath 用 \ 拼接出真实路径
        if cat.source == .smb {
            var stack = webdavPathStacks[id] ?? []
            stack.append(item.name)
            webdavPathStacks[id] = stack
            reloadWebDAVCategory(id)
            return
        }
        guard let baseConfig = cat.webdav else { return }
        // 优先用固化绝对 URL；旧数据没有该字段时才回退到基于当前目录的解析
        let childURL: URL?
        if !item.absoluteURL.isEmpty {
            childURL = URL(string: item.absoluteURL)
        } else if let currentURL = webdavCurrentURL(id, base: baseConfig) {
            childURL = WebDAVService.absoluteURL(from: item.href, base: currentURL)
        } else {
            childURL = nil
        }
        guard let dirURL = childURL else { return }

        var urls = webdavDirectoryURLStacks[id] ?? []
        if urls.isEmpty, let root = WebDAVService.makeURL(baseConfig) { urls = [root] }
        urls.append(dirURL)
        webdavDirectoryURLStacks[id] = urls

        // 路径文字栈仅用于界面显示
        var stack = webdavPathStacks[id] ?? []
        stack.append(item.name)
        webdavPathStacks[id] = stack
        reloadWebDAVCategory(id)
    }

    /// 返回 WebDAV 上一级目录：同步回退 URL 栈与显示栈
    func goUpWebDAVFolder(_ id: UUID) {
        var stack = webdavPathStacks[id] ?? []
        guard !stack.isEmpty else { return }
        stack.removeLast()
        webdavPathStacks[id] = stack
        if var urls = webdavDirectoryURLStacks[id], urls.count > 1 {
            urls.removeLast()
            webdavDirectoryURLStacks[id] = urls
        }
        reloadWebDAVCategory(id)
    }

    /// 当前网络目录的可读路径（WebDAV / SMB）
    func webdavPathText(_ id: UUID) -> String {
        guard let cat = categories.first(where: { $0.id == id }) else { return "" }
        let basePath: String
        if cat.source == .smb, let c = cat.smb { basePath = c.path }
        else if let c = cat.webdav { basePath = c.path }
        else { return "" }
        let stack = webdavPathStacks[id] ?? []
        guard !stack.isEmpty else { return basePath }
        let sep = cat.source == .smb ? "\\" : "/"
        var p = cat.source == .smb ? basePath.replacingOccurrences(of: "/", with: "\\") : basePath
        if !p.hasSuffix(sep) { p += sep }
        return p + stack.joined(separator: sep)
    }

    /// 删除分类：仅当分类下没有音乐时允许
    func deleteCategory(_ id: UUID) -> Bool {
        guard let cat = categories.first(where: { $0.id == id }) else { return false }
        // 仅本机（本地）分类需要校验是否为空；WebDAV / SMB 网络分类可直接删除（服务器端文件不受影响）
        if cat.source == .local && !cat.songs.isEmpty {
            toastMessage = "「\(cat.name)」下还有 \(cat.songs.count) 个媒体文件，请先删除"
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
            let videoCount = newSongs.filter { $0.isVideo }.count
            toastMessage = videoCount > 0
                ? "已导入 \(newSongs.count) 个媒体（含 \(videoCount) 个视频）"
                : "已导入 \(newSongs.count) 首音乐"
        }
    }

    /// 局域网上传回调：后台解析元数据并纳入当前本地分类（不阻塞上传响应）
    func handleLANUpload(fileURL: URL) {
        guard let cid = currentCategoryId,
              categories.contains(where: { $0.id == cid && $0.source == .local }) else {
            try? FileManager.default.removeItem(at: fileURL)
            toastMessage = "请先创建并进入一个本地分类"
            return
        }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self = self else { return }
            let song = self.importOne(url: fileURL)
            DispatchQueue.main.async {
                if let song = song {
                    self.addSongs([song], to: cid)
                    self.toastMessage = "已导入「\(song.title)」到「\(self.currentCategory?.name ?? "")」"
                } else {
                    try? FileManager.default.removeItem(at: fileURL)
                }
            }
        }
    }

    private func importOne(url: URL) -> Song? {
        let ext = url.pathExtension.lowercased()
        guard Song.isMediaFile(url.lastPathComponent) else { return nil }
        let isVideo = Song.isVideoFile(url.lastPathComponent)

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
                // 不在后台直接写 artworkCache（可能多线程竞争），显示时按需从磁盘加载
            }
        }

        let quality = qualityText(for: ext, isVideo: isVideo)
        return Song(title: title, artist: artist, album: isVideo ? "本地视频" : "本地音乐",
                    duration: duration, quality: quality,
                    fileName: uniqueName, artworkFile: artworkFile,
                    isVideo: isVideo, sourceType: "local")
    }

    private func qualityText(for ext: String, isVideo: Bool = false) -> String {
        if isVideo {
            switch ext {
            case "mkv": return "MKV · 视频"
            case "mov": return "MOV · 视频"
            case "avi": return "AVI · 视频"
            case "mp4", "m4v": return "MP4 · 视频"
            default: return "\(ext.uppercased()) · 视频"
            }
        }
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

    /// 视频缩略图生成用的资源：本地文件/已缓存网络文件返回本地 URL；
    /// WebDAV 返回带 userinfo 的 URL 并附 Authorization 头；SMB 未缓存返回 nil（显示占位图）。
    func thumbnailSource(for song: Song) -> (url: URL, headers: [String: String])? {
        if let name = song.fileName {
            let local = importedDir.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: local.path) { return (local, [:]) }
        }
        if let remote = song.remoteURL,
           let cached = webdavCacheMap[remote],
           FileManager.default.fileExists(atPath: cached) {
            return (URL(fileURLWithPath: cached), [:])
        }
        if let remote = song.remoteURL, let config = webdavConfig(for: song) {
            switch config {
            case .webdav(let c):
                guard let u = URL(string: WebDAVService.streamingURLString(remote: remote, config: c)) else { return nil }
                var headers: [String: String] = [:]
                if let auth = WebDAVService.authorizationHeader(c) { headers["Authorization"] = auth }
                return (u, headers)
            case .smb:
                return nil
            }
        }
        if let remote = song.remoteURL, let u = URL(string: remote) { return (u, [:]) }
        return nil
    }

    // MARK: - 播放
    /// 从媒体列表点播：记录来源分类，并固化当前（已排序）列表为播放队列
    /// - queue: 用户在列表里看到的排序后顺序，下一部/上一部严格按此跳转
    func playFromList(_ song: Song, categoryId: UUID, queue: [Song]? = nil) {
        playbackSourceCategoryId = categoryId
        // 固化播放队列：优先用列表传入的排序结果；否则退回分类原始列表
        playbackQueue = queue ?? (categories.first { $0.id == categoryId }?.songs ?? [])
        if playbackQueue.isEmpty { playbackQueue = [song] }
        // 统一关闭媒体列表 sheet，避免 sheet 与全屏播放页同时呈现产生冲突；
        // 返回时再按来源分类重新打开列表。
        enteredCategoryId = nil
        if song.isVideo {
            // 视频：等列表 sheet dismiss 完成后再弹出全屏播放页，避免同帧呈现冲突。
            // startVideoEngine 会立即创建引擎并 showVideoPlayer，网络视频边下边播。
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                self?.play(song)
            }
        } else {
            // 音频：跳转到「正在播放」页
            selectedTab = 0
            play(song)
        }
    }

    func play(_ song: Song) {
        // 切换媒体时先停掉上一条。
        // 关键：视频→视频切换时保留全屏层（showVideoPlayer 保持 true），
        // 否则 fullScreenCover 会被 dismiss 并触发 onDismiss，误杀刚创建的新引擎，导致「下一部/上一部无法加载视频」。
        let keepVideoScreen = song.isVideo && showVideoPlayer
        stopPlayback(silent: true, keepVideoScreen: keepVideoScreen)
        currentSong = song
        playedSeconds = 0
        progress = 0
        durationSeconds = song.duration
        isPlaying = true
        videoMediaTitle = song.title
        updateNowPlayingInfo()

        if song.isVideo {
            playVideo(song)
            return
        }
        playAudio(song)
    }

    /// 从播放界面返回来源媒体列表（音频播放页 / 视频全屏页通用）
    func backToSourceList() {
        // 视频全屏页需要关闭并释放引擎；音频页已在「正在播放」tab
        let wasVideo = currentSong?.isVideo == true
        if wasVideo {
            closeVideoPlayer()
        }
        // 切到媒体分类 tab；稍后再打开来源分类列表 sheet，
        // 避免与全屏播放页 dismiss / tab 切换在同一帧冲突
        selectedTab = 2
        guard let cid = playbackSourceCategoryId else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + (wasVideo ? 0.35 : 0.05)) {
            self.enteredCategoryId = cid
        }
    }

    /// 音频播放：统一用 FSPlayer 内核（本地 / WebDAV 下载后 / SMB 下载后）
    private func playAudio(_ song: Song) {
        if let remote = song.remoteURL, let config = webdavConfig(for: song) {
            playRemoteMedia(song, remote: remote, config: config, isAudio: true)
            return
        }

        if let name = song.fileName {
            let url = importedDir.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: url.path) {
                startMediaEngine(content: url.path, title: song.title, isAudio: true)
            } else {
                isPlaying = false
                toastMessage = "文件不存在，可能已被删除"
            }
        } else {
            isPlaying = false
        }
    }

    /// 网络媒体统一入口：
    /// - WebDAV：直接把带鉴权的 HTTP 流交给 FSPlayer 边下边播（不下载完整文件），立即弹出播放页
    /// - SMB：SMBClient 不支持 HTTP 流式，只能先下载到本地再播（播放页会显示加载进度）
    private func playRemoteMedia(_ song: Song, remote: String, config: RemoteConfig, isAudio: Bool) {
        mediaDownloadSpeed = 0
        mediaDownloadedBytes = 0
        webdavError = ""

        switch config {
        case .webdav(let c):
            // 命中缓存：秒开（缓存是之前 SMB 下载留下的，可复用）
            if let cached = webdavCacheMap[remote], FileManager.default.fileExists(atPath: cached) {
                startMediaEngine(content: cached, title: song.title, remoteURL: remote,
                                 headers: nil, isAudio: isAudio)
                return
            }
            // 关键：流式播放（边下边播，不下载完整文件）。鉴权双保险：
            // 1) URL 带 user:pass@host —— FFmpeg 原生转换为 Basic Auth；
            // 2) 同时下发 Authorization 请求头 —— performSelector 兼容下发。
            // 两条路任一生效即可鉴权，彻底解决「一直加载中」。
            let content = WebDAVService.streamingURLString(remote: remote, config: c)
            let headers = WebDAVService.authorizationHeader(c).map { "Authorization: \($0)\r\n" }
            startMediaEngine(content: content, title: song.title, remoteURL: remote,
                             headers: headers, isAudio: isAudio)

        case .smb(let c):
            // 视频：先弹出播放页显示加载进度；音频：留在正在播放页
            if let cached = webdavCacheMap[remote], FileManager.default.fileExists(atPath: cached) {
                startMediaEngine(content: cached, title: song.title, remoteURL: remote, isAudio: isAudio)
                return
            }
            if !isAudio { showVideoPlayer = true }
            webdavLoadProgress = 0
            toastMessage = "正在连接 SMB 网络媒体…"
            let item = WebDAVItem(name: (remote as NSString).lastPathComponent,
                                  href: remote, absoluteURL: remote, size: 0, isDirectory: false)
            SMBApiService.download(item: item, config: c,
                progress: { [weak self] p in
                    DispatchQueue.main.async {
                        guard let self = self, self.currentSong?.id == song.id else { return }
                        self.webdavLoadProgress = p
                    }
                },
                completion: { [weak self] result in
                    guard let self = self else { return }
                    DispatchQueue.main.async {
                        guard self.currentSong?.id == song.id else { return }
                        switch result {
                        case .success(let localURL):
                            self.webdavCacheMap[remote] = localURL.path
                            self.startMediaEngine(content: localURL.path, title: song.title,
                                                  remoteURL: remote, isAudio: isAudio)
                        case .failure(let err):
                            self.isPlaying = false
                            self.webdavError = "加载失败：\(err.localizedDescription)"
                            self.toastMessage = "加载失败：\(err.localizedDescription)"
                        }
                    }
                })
        }
    }

    /// 获取/创建音频用的隐藏渲染宿主（FSPlayer 需要一个 UIView 承载渲染层）
    private func audioHostView() -> UIView {
        if let host = audioRenderHost { return host }
        let host = UIView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        host.alpha = 0.01
        host.isUserInteractionEnabled = false
        if let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
           let window = scene.windows.first {
            window.addSubview(host)
        }
        audioRenderHost = host
        return host
    }

    /// 统一的 FSPlayer 引擎启动：音频/视频共用一套播放内核
    private func startMediaEngine(content: String, title: String, remoteURL: String? = nil,
                                  headers: String? = nil, isAudio: Bool) {
        let engine = VideoPlayerEngine(content: content, title: title, remoteURL: remoteURL,
                                       headers: headers, isAudio: isAudio)
        engine.onFinished = { [weak self] in
            DispatchQueue.main.async { self?.playNext(auto: true) }
        }
        videoEngine = engine
        if isAudio {
            // 音频：把渲染层挂到隐藏宿主，不弹出全屏视频页
            engine.attach(to: audioHostView())
            showVideoPlayer = false
        } else {
            // 视频：由 VideoRenderContainer 在视图出现后 attach
            showVideoPlayer = true
        }
        isPlaying = true
        updateNowPlayingInfo()
    }

    /// 视频播放（统一走 FSPlayer 内核）：
    /// - 本地视频直接用本地路径
    /// - WebDAV 网络视频用带 Authorization 头的流地址边下边播，立即弹出播放页
    /// - SMB 视频通过 SMBClient 下载到本地后再播放（SMBClient 不支持 HTTP 流式直连）
    private func playVideo(_ song: Song) {
        if let remote = song.remoteURL, let config = webdavConfig(for: song) {
            playRemoteMedia(song, remote: remote, config: config, isAudio: false)
            return
        }
        if let name = song.fileName {
            let url = importedDir.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: url.path) {
                startMediaEngine(content: url.path, title: song.title, isAudio: false)
            } else {
                isPlaying = false
                toastMessage = "视频文件不存在，可能已被删除"
            }
        } else {
            isPlaying = false
        }
    }

    /// 从「正在播放」页打开视频播放页：若引擎已被释放则按当前媒体重建，保证一定能弹出真实画面
    func openVideoPlayerFromNowPlaying() {
        guard let song = currentSong, song.isVideo else { return }
        if videoEngine == nil {
            play(song)
        } else {
            showVideoPlayer = true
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
            updateNowPlayingInfo()
        } catch {
            player = nil
            toastMessage = "无法播放该文件：\(error.localizedDescription)"
        }
    }

    /// 找到某首媒体所属的网络分类配置（WebDAV / SMB）
    private func webdavConfig(for song: Song) -> RemoteConfig? {
        for cat in categories {
            if cat.songs.contains(where: { $0.id == song.id }) {
                if cat.source == .webdav, let c = cat.webdav { return .webdav(c) }
                if cat.source == .smb, let c = cat.smb { return .smb(c) }
            }
        }
        return nil
    }

    func togglePlay() {
        guard currentSong != nil else { return }
        if let engine = videoEngine {
            // 音频/视频统一由 FSPlayer 引擎播放
            engine.togglePlay()
            isPlaying = engine.isPlaying
        } else {
            isPlaying.toggle()
        }
        updateNowPlayingInfo()
    }

    /// 清理 App 内缓存：视频缩略图 + 网络媒体下载缓存（SMB/WebDAV 缓存文件）。
    /// 不影响本地导入的原文件与音频封面（用户媒体数据）。
    func clearMediaCache() {
        // 1) 缩略图（内存 + 磁盘）
        ThumbnailStore.shared.clearAll()

        // 2) 网络媒体下载缓存文件（webdavCacheMap 指向的本地缓存 + smbcache 目录）
        var removed = 0
        for (_, path) in webdavCacheMap {
            if FileManager.default.fileExists(atPath: path) {
                try? FileManager.default.removeItem(atPath: path)
                removed += 1
            }
        }
        webdavCacheMap.removeAll()

        let smbDir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("smbcache", isDirectory: true)
        if let files = try? FileManager.default.contentsOfDirectory(at: smbDir, includingPropertiesForKeys: nil) {
            for f in files {
                try? FileManager.default.removeItem(at: f)
                removed += 1
            }
        }

        save()
        toastMessage = "已清除视频缩略图与 \(removed) 个缓存文件"
    }

    /// 停止播放
    /// - keepVideoScreen: 切换媒体时保留视频全屏层不 dismiss（避免 fullScreenCover 的 onDismiss 误杀新引擎）
    func stopPlayback(silent: Bool = false, keepVideoScreen: Bool = false) {
        player?.stop()
        player = nil
        videoEngine?.detach()
        videoEngine = nil
        // 清掉上一次音频渲染层，避免多个 FSPlayer 视图叠加
        audioRenderHost?.subviews.forEach { $0.removeFromSuperview() }
        if !keepVideoScreen {
            showVideoPlayer = false
        }
        isPlaying = false
        playedSeconds = 0
        progress = 0
        if !silent {
            currentSong = nil
            updateNowPlayingInfo()
        }
    }

    /// 关闭视频播放页 = 真实关闭：彻底停止引擎、清空当前媒体与系统媒体信息。
    /// 音频界面从此与视频完全隔离——关闭视频后不再残留视频音频、不再显示"视频正在播放"窗口。
    func closeVideoPlayer() {
        stopPlayback()
    }

    /// 当前播放队列：优先使用从列表点播时固化的排序列表，没有则用全部媒体
    private var activeQueue: [Song] {
        playbackQueue.isEmpty ? allSongs : playbackQueue
    }

    func playNext(auto: Bool = false) {
        let songs = activeQueue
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
            videoEngine?.detach()
            videoEngine = nil
            audioRenderHost?.subviews.forEach { $0.removeFromSuperview() }
            showVideoPlayer = false
            isPlaying = false
            playedSeconds = 0
            progress = 0
        } else {
            play(songs[0])
        }
    }

    func playPrevious() {
        let songs = activeQueue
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
        if let engine = videoEngine, dur > 0 {
            engine.seek(to: value * dur)
        } else if let p = player, dur > 0 {
            p.currentTime = value * dur
        }
        updateNowPlayingInfo()
    }

    func setVolume(_ value: Double) {
        volume = min(1, max(0, value))
        if let engine = videoEngine { engine.setVolume(Float(volume)) }
        save()
    }

    private func setupProgressTimer() {
        progressTimer = Timer.publish(every: 0.5, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                guard let self = self, self.isPlaying else { return }
                // 音频/视频统一从 FSPlayer 引擎读取进度（结束由引擎回调 onFinished 处理）
                if let engine = self.videoEngine {
                    self.playedSeconds = engine.currentTime
                    if engine.duration > 0 { self.durationSeconds = engine.duration }
                    self.progress = engine.duration > 0 ? engine.currentTime / engine.duration : 0
                } else if let p = self.player {
                    // 兼容旧路径：AVAudioPlayer（现已不再用于常规播放）
                    self.playedSeconds = p.currentTime
                    self.durationSeconds = p.duration
                    self.progress = p.duration > 0 ? p.currentTime / p.duration : 0
                    if !p.isPlaying && p.currentTime > 0 {
                        self.playNext(auto: true)
                    }
                }
                self.updateNowPlayingInfo()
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
                    if let engine = self.videoEngine, engine.isPlaying { engine.togglePlay() }
                    self.isPlaying = false
                    self.updateNowPlayingInfo()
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
        let valid = cid != nil && categories.contains { $0.id == cid && $0.source == .local }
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
        SubtitleService.cleanExpired()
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
