//
//  VideoPlayerEngine.swift
//  MusicPlayer
//
//  视频播放引擎：Swift 侧包装 FSVideoPlayerAdapter，管理播放状态、字幕与横竖屏
//

import Foundation
import SwiftUI
import UIKit
import AVFoundation

/// 视频画面方向
enum VideoOrientation: String {
    case auto = "auto"        // 跟随视频原始宽高比
    case portrait = "portrait"
    case landscape = "landscape"
}

/// 视频播放引擎（每个视频页一个实例）
class VideoPlayerEngine: ObservableObject {
    /// 引擎唯一标识：切换媒体时用于强制重建视频页/渲染容器，避免旧视图复用导致新引擎画面不显示
    let id = UUID()
    @Published var isPlaying: Bool = false
    /// 静音状态：视频默认静音，音频默认不静音；点击喇叭图标切换
    @Published var isMuted: Bool = true
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var isPrepared: Bool = false
    @Published var naturalSize: CGSize = .zero
    @Published var errorMessage: String = ""

    // 字幕
    @Published var subtitleCandidates: [SubtitleCandidate] = []
    @Published var subtitleLoading: Bool = false
    @Published var subtitleActive: Bool = false
    @Published var currentSubtitleName: String = ""
    /// 当前激活字幕的唯一 ID（用 UUID 判定勾选，避免同名 displayName 导致多条同时勾选）
    @Published var activeSubtitleID: UUID? = nil
    @Published var subtitleStreams: [FSStreamInfo] = []
    @Published var selectedSubtitleIndex: Int = -1
    /// 在线字幕请求序号：快速连点时只让最后一次生效，避免多个下载回调并发挂载导致勾选多条
    private var subtitleRequestToken: Int = 0

    // 方向
    @Published var orientation: VideoOrientation = .auto

    // 缓冲 / 加载速率（供网络流加载提示显示）
    @Published var bufferedSeconds: Double = 0
    @Published var loadSpeedText: String = ""

    private var adapter: FSVideoPlayerAdapter?
    private weak var containerView: UIView?
    private let content: String
    let mediaTitle: String
    private let remoteURL: String?
    private let headers: String?
    /// 音频模式：不自动匹配字幕、不参与横竖屏，进度仍照常同步
    let isAudio: Bool
    private var subtitleFiles: [URL] = []
    private var bufferTimer: Timer?

    /// 播放结束回调（用于自动下一首）
    var onFinished: (() -> Void)?

    init(content: String, title: String, remoteURL: String? = nil, headers: String? = nil, isAudio: Bool = false) {
        self.content = content
        self.mediaTitle = title
        self.remoteURL = remoteURL
        self.headers = headers
        self.isAudio = isAudio
        // 视频默认静音；音频（隐藏宿主播放）不静音，音量交给系统
        self.isMuted = !isAudio
    }

    /// 在渲染视图容器出现后调用，创建并启动播放器
    func attach(to view: UIView) {
        guard adapter == nil else { return }
        self.containerView = view
        let a = FSVideoPlayerAdapter(content: content, containerView: view, headers: headers)
        self.adapter = a

        a.onPrepared = { [weak self] in
            guard let self = self else { return }
            self.isPrepared = true
            self.duration = a.duration
            self.refreshStreams()
            // 在线字幕默认不启用：仅预搜索候选列表，用户手动点选后才激活显示
            if !self.isAudio { self.prepareSubtitleCandidates() }
        }
        a.onFinish = { [weak self] in
            guard let self = self else { return }
            self.isPlaying = false
            self.onFinished?()
        }
        a.onStateChanged = { [weak self] playing in
            self?.isPlaying = playing
        }
        a.onTimeUpdated = { [weak self] cur, dur in
            guard let self = self else { return }
            self.currentTime = cur
            if dur > 0 { self.duration = dur }
        }
        a.onNaturalSize = { [weak self] size in
            guard let self = self else { return }
            self.naturalSize = size
        }
        a.onStreamsChanged = { [weak self] in
            self?.refreshStreams()
        }
        a.onError = { [weak self] msg in
            guard let self = self else { return }
            self.errorMessage = msg
            self.isPlaying = false
        }

        // 应用静音状态：视频默认静音（音量 0）；取消静音后引擎保持满值，
        // 实际音量完全由系统音量键 / MPVolumeView 决定，避免引擎二次衰减。
        applyVolume()
        startBufferSampling()
        a.prepareAndPlay()
    }

    /// 采样 playableDuration 的增长，估算网络加载速率（秒/秒：1.0x 表示边下边播跟得上）。
    /// 流式播放时缓冲会持续增长；即使已 prepared，也持续显示速率一段时间，方便用户感知下载速度。
    private func startBufferSampling() {
        bufferTimer?.invalidate()
        var lastBuffered: Double = 0
        var stableCount = 0
        bufferTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self = self, let a = self.adapter else { return }
            let p = a.playableDuration
            let delta = p - lastBuffered
            lastBuffered = p
            self.bufferedSeconds = p
            if delta > 0.02 {
                // 每 0.5 秒缓冲的秒数 ×2 = 约等于几倍速
                let rate = delta * 2.0
                self.loadSpeedText = String(format: "%.1fx", rate)
                stableCount = 0
            } else {
                stableCount += 1
                // 缓冲停滞超过 ~4 秒才清掉速率，避免频繁闪烁
                if stableCount > 8 { self.loadSpeedText = "" }
            }
        }
    }

    func detach() {
        bufferTimer?.invalidate()
        bufferTimer = nil
        adapter?.shutdown()
        adapter = nil
    }

    deinit {
        bufferTimer?.invalidate()
        adapter?.shutdown()
    }

    // MARK: - 播放控制
    func togglePlay() {
        guard let a = adapter else { return }
        if a.isPlaying() {
            a.pause()
        } else {
            a.play()
        }
        isPlaying = a.isPlaying()
    }

    func seek(to seconds: Double) {
        guard let a = adapter else { return }
        a.currentTime = seconds
        currentTime = seconds
    }

    func setRate(_ rate: Float) {
        adapter?.playbackRate = rate
    }

    func setVolume(_ volume: Float) {
        adapter?.playbackVolume = volume
    }

    /// 切换静音：静音时音量 0；取消静音时按当前系统音量播放（引擎不二次衰减）
    func toggleMute() {
        isMuted.toggle()
        applyVolume()
    }

    private func applyVolume() {
        guard let a = adapter else { return }
        if isMuted {
            a.playbackVolume = 0
        } else {
            // 引擎保持满值，实际音量交由系统音量键 / MPVolumeView 控制，
            // 即“根据目前系统音量播放”，避免二次衰减导致声音偏小。
            a.playbackVolume = 1.0
        }
    }

    func setFillScreen(_ fill: Bool) {
        adapter?.setFillScreen(fill)
    }

    func setRotation(_ degrees: Int) {
        adapter?.setRotationDegrees(Int32(degrees))
    }

    // MARK: - 字幕
    /// 按片名预搜索迅雷在线字幕，只列出候选供用户手动选择，默认不激活任何字幕
    private func prepareSubtitleCandidates() {
        let name = mediaTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        subtitleLoading = true
        SubtitleService.search(name: name) { [weak self] result in
            guard let self = self else { return }
            self.subtitleLoading = false
            switch result {
            case .success(let list):
                self.subtitleCandidates = list
            case .failure:
                self.subtitleCandidates = []
            }
        }
    }

    /// 用户手动重新搜索字幕
    func searchSubtitle(name: String? = nil) {
        let query = (name ?? mediaTitle).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        subtitleLoading = true
        SubtitleService.search(name: query) { [weak self] result in
            guard let self = self else { return }
            self.subtitleLoading = false
            if case .success(let list) = result { self.subtitleCandidates = list }
        }
    }

    /// 下载并激活某条在线字幕（严格单选：先关闭旧轨再挂载新轨；快速连点只认最后一次）
    func activate(candidate: SubtitleCandidate) {
        // 若点选的正是当前字幕，忽略，避免重复挂载
        if subtitleActive && activeSubtitleID == candidate.id { return }
        // 递增请求序号：使之前所有在途下载回调作废，只保留最后一次点击
        subtitleRequestToken += 1
        let token = subtitleRequestToken
        // 立即关闭旧字幕，界面上不再显示旧字幕的勾选状态
        adapter?.closeSubtitle()
        subtitleActive = false
        currentSubtitleName = ""
        activeSubtitleID = nil
        selectedSubtitleIndex = -1
        subtitleLoading = true
        SubtitleService.download(candidate: candidate) { [weak self] result in
            guard let self = self else { return }
            // 过期请求（用户又点了别的/隐藏了字幕）直接丢弃，杜绝多条叠加
            guard self.subtitleRequestToken == token else { return }
            self.subtitleLoading = false
            switch result {
            case .success(let url):
                // 单选关键：再次关闭当前字幕轨，再挂载新字幕
                self.adapter?.closeSubtitle()
                let ok = self.adapter?.loadSubtitle(url, activate: true) ?? false
                if ok {
                    self.subtitleActive = true
                    self.currentSubtitleName = candidate.displayName
                    self.activeSubtitleID = candidate.id
                    self.refreshStreams()
                } else {
                    self.errorMessage = "字幕挂载失败，请重试"
                }
            case .failure(let err):
                self.errorMessage = "字幕下载失败：\(err.localizedDescription)"
            }
        }
    }

    /// 隐藏在线字幕
    func hideSubtitle() {
        subtitleRequestToken += 1   // 作废在途下载，避免隐藏后又被回调激活
        adapter?.closeSubtitle()
        subtitleActive = false
        currentSubtitleName = ""
        activeSubtitleID = nil
        selectedSubtitleIndex = -1
        subtitleLoading = false
        refreshStreams()
    }

    /// 选择内置/外挂字幕流
    func selectSubtitleStream(_ index: Int) {
        subtitleRequestToken += 1   // 切换字幕流时作废在途在线字幕下载
        adapter?.selectStream(Int32(index))
        selectedSubtitleIndex = index
        activeSubtitleID = nil
        subtitleActive = true
        if let s = subtitleStreams.first(where: { $0.index == Int32(index) }) {
            currentSubtitleName = s.title
        }
    }

    private func refreshStreams() {
        let streams = adapter?.streamsInfo() ?? []
        subtitleStreams = streams.filter { $0.type == "timedtext" || $0.type == "subtitle" }
    }
}

// MARK: - 字幕流信息的可识别包装
extension FSStreamInfo: Identifiable {
    public var id: Int { Int(index) }
}
