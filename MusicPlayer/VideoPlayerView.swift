//
//  VideoPlayerView.swift
//  MusicPlayer
//
//  视频播放界面：全屏视频 + 浮动毛玻璃控件 + 在线字幕 + 横竖屏
//  设计参考 SenPlayer：深色极简、居中文件名、细进度条、圆形"字"字幕按钮
//

import SwiftUI
import UIKit

struct VideoPlayerView: View {
    @EnvironmentObject var state: AppState
    @ObservedObject var engine: VideoPlayerEngine
    @Environment(\.dismiss) var dismiss

    @State private var showControls = true
    @State private var showSubtitlePanel = false
    @State private var subtitleSearchText = ""
    @State private var hideTimer: Timer?

    private var isLandscape: Bool { engine.naturalSize.width > engine.naturalSize.height }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            // 视频渲染画布
            VideoRenderContainer(engine: engine)
                .ignoresSafeArea()
                .onTapGesture { toggleControls() }

            // 顶部 / 底部黑色渐变遮罩（提升控件对比度）
            VStack {
                LinearGradient(colors: [Color.black.opacity(0.65), Color.black.opacity(0)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: 140)
                Spacer()
                LinearGradient(colors: [Color.black.opacity(0), Color.black.opacity(0.78)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: 190)
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .opacity(showControls ? 1 : 0)

            // 加载中（网络流边下边播：显示缓冲进度与实时速率）
            if !engine.isPrepared && engine.errorMessage.isEmpty {
                loadingView
            }

            // 顶部栏：居中文件名 + 右上圆形关闭
            VStack {
                topBar
                    .opacity(showControls ? 1 : 0)
                Spacer()
            }

            // 底部控制条：细进度条 + 时间 + 控制行
            VStack {
                Spacer()
                bottomBar
                    .opacity(showControls ? 1 : 0)
            }

            // 错误提示
            if !engine.errorMessage.isEmpty {
                errorOverlay
            }

            // 字幕面板：全屏遮罩 + 居中面板，横竖屏都完整可见，点击外部可关闭
            if showSubtitlePanel {
                GeometryReader { geo in
                    ZStack {
                        Color.black.opacity(0.5)
                            .ignoresSafeArea()
                            .onTapGesture { withAnimation { showSubtitlePanel = false } }
                        subtitlePanel
                            .frame(width: min(380, geo.size.width - 32))
                            .frame(maxHeight: geo.size.height - 60)
                    }
                }
                .transition(.opacity)
            }
        }
        .statusBar(hidden: true)
        .onAppear {
            // 进入视频页：临时允许横屏（App 其他界面始终锁定竖屏）
            OrientationLock.shared.isVideoFullScreen = true
            scheduleHideControls()
            applyOrientation(engine.orientation)
        }
        .onChange(of: engine.naturalSize) { _ in
            if engine.orientation == .auto { applyOrientation(.auto) }
        }
    }

    // MARK: - 加载中
    private var loadingView: some View {
        VStack(spacing: 14) {
            ProgressView().tint(.white).scaleEffect(1.1)
            Text("正在加载…").font(.subheadline.weight(.medium)).foregroundStyle(.white.opacity(0.9))
            if engine.bufferedSeconds > 0 {
                Text("已缓冲 \(Int(engine.bufferedSeconds)) 秒")
                    .font(.caption).foregroundStyle(.white.opacity(0.7))
            }
            if !engine.loadSpeedText.isEmpty {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.down.circle.fill").font(.caption2)
                    Text("下载速率 \(engine.loadSpeedText)")
                        .font(.caption.monospacedDigit())
                }
                .foregroundStyle(Theme.accent)
            }
        }
        .padding(.horizontal, 26).padding(.vertical, 20)
        .background(.ultraThinMaterial)
        .environment(\.colorScheme, .dark)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.white.opacity(0.12), lineWidth: 0.5))
    }

    // MARK: - 顶部栏
    private var topBar: some View {
        HStack(alignment: .top, spacing: 12) {
            // 左侧占位，保证文件名真正居中
            HStack(spacing: 8) {
                glassButton(systemImage: orientationIcon, size: 30) { cycleOrientation() }
            }
            .frame(minWidth: 44)

            // 居中文件名（单行截断）
            VStack(spacing: 3) {
                Text(engine.mediaTitle)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(isLandscape ? "视频播放" : "慕音 · 视频")
                    .font(.caption2).foregroundStyle(.white.opacity(0.6))
            }
            .frame(maxWidth: .infinity)

            // 右上圆形关闭 X
            glassButton(systemImage: "xmark", size: 34) { close() }
            .frame(minWidth: 44)
        }
        .padding(.horizontal, 18)
        .padding(.top, max(8, topSafeInset))
    }

    // MARK: - 底部控制条
    private var bottomBar: some View {
        VStack(spacing: 16) {
            // 细进度条 + 时间
            HStack(spacing: 12) {
                Text(Song.formatTime(engine.currentTime))
                    .font(.caption.monospacedDigit()).foregroundStyle(.white.opacity(0.9))
                    .frame(minWidth: 44, alignment: .trailing)
                progressBar
                Text(Song.formatTime(engine.duration))
                    .font(.caption.monospacedDigit()).foregroundStyle(.white.opacity(0.9))
                    .frame(minWidth: 44, alignment: .leading)
            }

            // 控制行：左右两列等宽 → 播放按钮精确居中；其余按钮按当前顺序分布左右，尺寸缩小约 50%
            HStack(alignment: .center, spacing: 20) {
                // 左列：上一集（靠右，贴近播放按钮）
                HStack(spacing: 0) {
                    controlButton(systemImage: "backward.end.fill", size: 17) { state.playPrevious() }
                        .frame(width: 40, height: 40)
                }
                .frame(maxWidth: .infinity, alignment: .trailing)

                // 中：播放/暂停（固定 44，精确居中）
                playPauseButton
                    .frame(width: 44, height: 44)

                // 右列：下一集 + 喇叭 + 字（靠左，贴近播放按钮）
                HStack(spacing: 14) {
                    controlButton(systemImage: "forward.end.fill", size: 17) { state.playNext() }
                        .frame(width: 40, height: 40)
                    muteButton
                        .frame(width: 40, height: 40)
                    subtitleButtonSmall
                        .frame(width: 40, height: 40)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, max(22, bottomSafeInset))
    }

    // 播放/暂停按钮（缩小约 50%）
    private var playPauseButton: some View {
        Button { engine.togglePlay() } label: {
            ZStack {
                Circle().fill(Material.ultraThin)
                Circle().stroke(Color.white.opacity(0.28), lineWidth: 0.8)
                Image(systemName: engine.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .offset(x: engine.isPlaying ? 0 : 1)
            }
        }
        .buttonStyle(.plain)
        .environment(\.colorScheme, .dark)
    }

    // 喇叭静音按钮：默认静音（speaker.slash），点击后按系统音量播放
    private var muteButton: some View {
        Button { engine.toggleMute() } label: {
            ZStack {
                Circle().fill(Material.ultraThin)
                Circle().stroke(Color.white.opacity(engine.isMuted ? 0.5 : 0.22), lineWidth: 0.8)
                Image(systemName: engine.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
            }
        }
        .buttonStyle(.plain)
        .environment(\.colorScheme, .dark)
    }

    // 圆形"字"字幕按钮（缩小约 50%）
    private var subtitleButtonSmall: some View {
        Button { showSubtitlePanel.toggle() } label: {
            ZStack {
                Circle().fill(engine.subtitleActive
                              ? AnyShapeStyle(Theme.accent.opacity(0.9))
                              : AnyShapeStyle(Material.ultraThin))
                Circle().stroke(Color.white.opacity(engine.subtitleActive ? 0.5 : 0.22), lineWidth: 0.8)
                Text("字").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
            }
        }
        .buttonStyle(.plain)
        .environment(\.colorScheme, .dark)
    }

    // 细进度条（可点击/拖动 seek）
    private var progressBar: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let ratio = engine.duration > 0 ? min(max(engine.currentTime / engine.duration, 0), 1) : 0
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.28)).frame(height: 3)
                Capsule().fill(Theme.accent).frame(width: w * ratio, height: 3)
                // 缓冲轨道
                if engine.duration > 0 && engine.bufferedSeconds > 0 {
                    Capsule().fill(Color.white.opacity(0.18))
                        .frame(width: w * min(engine.bufferedSeconds / engine.duration, 1), height: 3)
                }
                Circle().fill(.white).frame(width: 11, height: 11)
                    .offset(x: w * ratio - 5.5)
                    .shadow(radius: 2)
            }
            .frame(height: 24)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                let p = min(max(0, value.location.x / w), 1)
                engine.seek(to: p * engine.duration)
            })
        }
        .frame(height: 24)
    }

    // MARK: - 通用玻璃按钮
    private func glassButton(systemImage: String, size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action, label: {
            ZStack {
                Circle().fill(Material.ultraThin)
                Circle().stroke(Color.white.opacity(0.22), lineWidth: 0.8)
                Image(systemName: systemImage).font(.system(size: size, weight: .semibold)).foregroundStyle(.white)
            }
            .frame(width: 44, height: 44)
        })
        .buttonStyle(.plain)
        .environment(\.colorScheme, .dark)
    }

    private func controlButton(systemImage: String, size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action, label: {
            Image(systemName: systemImage).font(.system(size: size, weight: .semibold)).foregroundStyle(.white)
        })
        .buttonStyle(.plain)
        .frame(width: 52, height: 52)
        .contentShape(Circle())
    }

    // MARK: - 安全区
    private var topSafeInset: CGFloat {
        (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.windows.first?.safeAreaInsets.top ?? 0
    }
    private var bottomSafeInset: CGFloat {
        (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.windows.first?.safeAreaInsets.bottom ?? 0
    }

    // MARK: - 错误提示
    private var errorOverlay: some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 34)).foregroundStyle(.yellow)
            Text(engine.errorMessage).font(.subheadline).foregroundStyle(.white)
                .multilineTextAlignment(.center)
            HStack(spacing: 12) {
                Button("返回列表") { close() }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 18).padding(.vertical, 9)
                    .background(.ultraThinMaterial).clipShape(Capsule())
                Button("重试") {
                    state.openVideoPlayerFromNowPlaying()
                }
                .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                .padding(.horizontal, 18).padding(.vertical, 9)
                .background(Theme.accent).clipShape(Capsule())
            }
        }
        .padding(24)
        .background(.ultraThinMaterial)
        .environment(\.colorScheme, .dark)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .padding(.horizontal, 36)
    }

    // MARK: - 字幕面板（居中显示，横竖屏完整可见）
    private var subtitlePanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("在线字幕").font(.headline).foregroundStyle(.white)
                Spacer()
                Button { showSubtitlePanel = false } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title2).foregroundStyle(.white.opacity(0.8))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            HStack(spacing: 8) {
                TextField("输入片名搜索字幕", text: $subtitleSearchText)
                    .padding(10).background(Theme.card).clipShape(RoundedRectangle(cornerRadius: 10))
                    .foregroundStyle(.white)
                Button { engine.searchSubtitle(name: subtitleSearchText) } label: {
                    Text("搜索").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .background(Theme.accent).clipShape(RoundedRectangle(cornerRadius: 10))
                }
            }
            if engine.subtitleLoading {
                HStack { ProgressView().tint(Theme.accent); Text("正在匹配字幕…").font(.caption).foregroundStyle(.white.opacity(0.7)) }
            }
            Button { engine.hideSubtitle() } label: {
                HStack {
                    Image(systemName: "eye.slash").foregroundStyle(.white)
                    Text("隐藏在线字幕").font(.subheadline).foregroundStyle(.white)
                }
                .frame(maxWidth: .infinity).padding(10)
                .background(Theme.card).clipShape(RoundedRectangle(cornerRadius: 10))
            }
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(engine.subtitleCandidates) { item in
                        Button { engine.activate(candidate: item) } label: {
                            HStack(spacing: 8) {
                                Image(systemName: engine.currentSubtitleName == item.displayName ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(Theme.accent)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.name).font(.caption.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                                    Text(item.ext.uppercased() + " · " + item.languages.joined(separator: "/"))
                                        .font(.caption2).foregroundStyle(.white.opacity(0.6))
                                }
                                Spacer()
                            }
                            .padding(9).background(Theme.card2).clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                    }
                    if engine.subtitleCandidates.isEmpty && !engine.subtitleLoading {
                        Text("未匹配到在线字幕，可手动输入片名搜索")
                            .font(.caption).foregroundStyle(.white.opacity(0.6)).padding(.vertical, 16)
                    }
                }
            }
        }
        .padding(14)
        .background(.ultraThinMaterial)
        .environment(\.colorScheme, .dark)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.white.opacity(0.14), lineWidth: 0.5))
    }

    // MARK: - 方向
    private var orientationIcon: String {
        switch engine.orientation {
        case .auto: return "rectangle.on.rectangle.angled"
        case .portrait: return "rectangle.portrait"
        case .landscape: return "rectangle"
        }
    }

    private func cycleOrientation() {
        let next: VideoOrientation
        switch engine.orientation {
        case .auto: next = isLandscape ? .portrait : .landscape
        case .portrait: next = .landscape
        case .landscape: next = .auto
        }
        engine.orientation = next
        applyOrientation(next)
    }

    private func applyOrientation(_ mode: VideoOrientation) {
        let landscape: Bool
        switch mode {
        case .auto: landscape = isLandscape
        case .portrait: landscape = false
        case .landscape: landscape = true
        }
        DispatchQueue.main.async {
            if #available(iOS 16.0, *) {
                guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene else { return }
                let mask: UIInterfaceOrientationMask = landscape ? .landscapeRight : .portrait
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask))
                scene.windows.first?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            } else {
                UIDevice.current.setValue(landscape ? UIInterfaceOrientation.landscapeRight.rawValue : UIInterfaceOrientation.portrait.rawValue,
                                          forKey: "orientation")
            }
        }
    }

    // MARK: - 控制条显隐
    private func toggleControls() {
        withAnimation(.easeInOut(duration: 0.2)) { showControls.toggle() }
        if showControls { scheduleHideControls() }
    }
    private func scheduleHideControls() {
        hideTimer?.invalidate()
        hideTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: false) { _ in
            DispatchQueue.main.async { withAnimation(.easeInOut(duration: 0.2)) { showControls = false } }
        }
    }

    private func close() {
        hideTimer?.invalidate()
        // 退出视频页：恢复 App 全局竖屏
        OrientationLock.shared.isVideoFullScreen = false
        OrientationLock.shared.apply()
        state.backToSourceList()
    }
}

// MARK: - 视频渲染容器（桥接 UIKit，承载 FSPlayer 的渲染视图）
struct VideoRenderContainer: UIViewRepresentable {
    @ObservedObject var engine: VideoPlayerEngine

    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.backgroundColor = .black
        DispatchQueue.main.async {
            self.engine.attach(to: view)
        }
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {}

    static func dismantleUIView(_ uiView: UIView, coordinator: ()) {}
}
