//
//  VideoPlayerView.swift
//  MusicPlayer
//
//  视频播放界面：FSPlayer 渲染 + 控制条 + 在线字幕 + 横竖屏切换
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

            // 首次缓冲提示（网络流边下边播，准备完成前FSPlayer画面为黑）
            if !engine.isPrepared && engine.errorMessage.isEmpty {
                VStack(spacing: 12) {
                    ProgressView().tint(.white)
                    Text("正在加载网络视频…").font(.caption).foregroundStyle(.white.opacity(0.85))
                    if engine.bufferedSeconds > 0 {
                        Text("已缓冲 \(Int(engine.bufferedSeconds)) 秒\(engine.loadSpeedText.isEmpty ? "" : " · 速率 \(engine.loadSpeedText)")")
                            .font(.caption2).foregroundStyle(.white.opacity(0.65))
                    }
                }
                .padding(.horizontal, 24).padding(.vertical, 18)
                .background(Color.black.opacity(0.55)).clipShape(RoundedRectangle(cornerRadius: 14))
            }

            // 顶部栏
            VStack {
                HStack(spacing: 14) {
                    Button { close() } label: {
                        Image(systemName: "chevron.down")
                            .font(.title2.weight(.semibold)).foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                            .background(Color.black.opacity(0.45)).clipShape(Circle())
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(engine.mediaTitle).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                            .lineLimit(1)
                        Text("慕音 · 视频播放").font(.caption2).foregroundStyle(.white.opacity(0.7))
                    }
                    Spacer()
                    // 字幕按钮
                    Button { showSubtitlePanel.toggle() } label: {
                        Image(systemName: engine.subtitleActive ? "captions.bubble.fill" : "captions.bubble")
                            .font(.title3).foregroundStyle(engine.subtitleActive ? Theme.accent : .white)
                            .frame(width: 40, height: 40)
                            .background(Color.black.opacity(0.45)).clipShape(Circle())
                    }
                    // 横竖屏按钮
                    Button { cycleOrientation() } label: {
                        Image(systemName: orientationIcon)
                            .font(.title3).foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                            .background(Color.black.opacity(0.45)).clipShape(Circle())
                    }
                }
                .padding(.horizontal, 16).padding(.top, 8)
                .opacity(showControls ? 1 : 0)
                Spacer()
            }

            // 底部控制条
            VStack(spacing: 10) {
                HStack(spacing: 16) {
                    Text(Song.formatTime(engine.currentTime)).monospacedDigit()
                        .font(.caption).foregroundStyle(.white)
                    Slider(value: Binding(
                        get: { engine.duration > 0 ? engine.currentTime / engine.duration : 0 },
                        set: { engine.seek(to: $0 * engine.duration) }
                    ), in: 0...1)
                    .tint(Theme.accent)
                    Text(Song.formatTime(engine.duration)).monospacedDigit()
                        .font(.caption).foregroundStyle(.white)
                }
                HStack(spacing: 30) {
                    Button { engine.seek(to: max(0, engine.currentTime - 10)) } label: {
                        Image(systemName: "gobackward.10").font(.title2).foregroundStyle(.white)
                    }
                    Button { engine.togglePlay() } label: {
                        Image(systemName: engine.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                            .font(.system(size: 48)).foregroundStyle(.white)
                    }
                    Button { engine.seek(to: min(engine.duration, engine.currentTime + 10)) } label: {
                        Image(systemName: "goforward.10").font(.title2).foregroundStyle(.white)
                    }
                    Button { state.playNext() } label: {
                        Image(systemName: "forward.end.fill").font(.title2).foregroundStyle(.white)
                    }
                }
                if engine.subtitleActive && !engine.currentSubtitleName.isEmpty {
                    Text("字幕：\(engine.currentSubtitleName)")
                        .font(.caption2).foregroundStyle(Theme.accent).lineLimit(1)
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 24)
            .opacity(showControls ? 1 : 0)

            // 错误提示
            if !engine.errorMessage.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill").font(.title).foregroundStyle(Theme.red)
                    Text(engine.errorMessage).font(.subheadline).foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                    Button("返回") { close() }.foregroundStyle(Theme.accent)
                }
                .padding(20).background(Color.black.opacity(0.8)).clipShape(RoundedRectangle(cornerRadius: 16))
                .padding(.horizontal, 40)
            }

            // 字幕面板
            if showSubtitlePanel {
                subtitlePanel
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .onAppear {
            scheduleHideControls()
            // 根据视频原始比例自动选择横竖屏
            applyOrientation(engine.orientation)
        }
        .onChange(of: engine.naturalSize) { _ in
            if engine.orientation == .auto { applyOrientation(.auto) }
        }
    }

    // MARK: - 字幕面板
    private var subtitlePanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("在线字幕").font(.headline).foregroundStyle(.white)
                Spacer()
                Button { showSubtitlePanel = false } label: {
                    Image(systemName: "xmark").foregroundStyle(.white)
                }
            }
            HStack(spacing: 8) {
                TextField("输入片名搜索字幕", text: $subtitleSearchText)
                    .padding(10).background(Theme.card).clipShape(RoundedRectangle(cornerRadius: 10))
                    .foregroundStyle(.white)
                Button { engine.searchSubtitle(name: subtitleSearchText) } label: {
                    Text("搜索").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .background(Theme.gradient()).clipShape(RoundedRectangle(cornerRadius: 10))
                }
            }
            if engine.subtitleLoading {
                HStack { ProgressView().tint(Theme.accent); Text("正在匹配字幕…").font(.caption).foregroundStyle(Theme.sub) }
            }
            Button {
                engine.hideSubtitle()
            } label: {
                HStack {
                    Image(systemName: "eye.slash").foregroundStyle(.white)
                    Text("隐藏在线字幕").font(.subheadline).foregroundStyle(.white)
                }
                .frame(maxWidth: .infinity).padding(12)
                .background(Theme.card).clipShape(RoundedRectangle(cornerRadius: 10))
            }

            ScrollView {
                VStack(spacing: 8) {
                    ForEach(engine.subtitleCandidates) { item in
                        Button { engine.activate(candidate: item) } label: {
                            HStack(spacing: 8) {
                                Image(systemName: engine.currentSubtitleName == item.displayName ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(Theme.accent)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.name).font(.caption.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                                    Text(item.ext.uppercased() + " · " + item.languages.joined(separator: "/"))
                                        .font(.caption2).foregroundStyle(Theme.sub)
                                }
                                Spacer()
                            }
                            .padding(10).background(Theme.card2).clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                    }
                    if engine.subtitleCandidates.isEmpty && !engine.subtitleLoading {
                        Text("未匹配到在线字幕，可手动输入片名搜索")
                            .font(.caption).foregroundStyle(Theme.sub).padding(.vertical, 20)
                    }
                }
            }
            .frame(maxHeight: 300)
        }
        .padding(16)
        .frame(width: min(360, UIScreen.main.bounds.width * 0.9))
        .background(Color.black.opacity(0.92))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .position(x: UIScreen.main.bounds.width - min(360, UIScreen.main.bounds.width * 0.9) / 2 - 8,
                  y: UIScreen.main.bounds.height / 2)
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
        engine.setRotation(landscape ? 0 : 0)
        DispatchQueue.main.async {
            if #available(iOS 16.0, *) {
                guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene else { return }
                let mask: UIInterfaceOrientationMask = landscape ? .landscapeRight : .portrait
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask))
                scene.windows.first?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            } else {
                // iOS 15 及以下：通过 KVC 切换方向（部署目标 16，仅作兼容兜底）
                UIDevice.current.setValue(landscape ? UIInterfaceOrientation.landscapeRight.rawValue : UIInterfaceOrientation.portrait.rawValue,
                                          forKey: "orientation")
            }
        }
    }

    // MARK: - 控制条显隐
    private func toggleControls() {
        withAnimation { showControls.toggle() }
        if showControls { scheduleHideControls() }
    }
    private func scheduleHideControls() {
        hideTimer?.invalidate()
        hideTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: false) { _ in
            DispatchQueue.main.async { withAnimation { showControls = false } }
        }
    }

    private func close() {
        hideTimer?.invalidate()
        // 返回来源媒体列表（内部会关闭全屏、释放引擎、切回媒体分类并打开列表）
        state.backToSourceList()
    }
}

// MARK: - 视频渲染容器（桥接 UIKit，承载 FSPlayer 的渲染视图）
struct VideoRenderContainer: UIViewRepresentable {
    @ObservedObject var engine: VideoPlayerEngine

    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.backgroundColor = .black
        // 延迟到布局完成后 attach，保证渲染视图 frame 正确
        DispatchQueue.main.async {
            self.engine.attach(to: view)
        }
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {}

    static func dismantleUIView(_ uiView: UIView, coordinator: ()) {
        // 引擎生命周期由 VideoPlayerEngine.deinit / closeVideoPlayer 管理
    }
}
