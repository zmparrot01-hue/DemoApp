//
//  NowPlayingView.swift
//  MusicPlayer
//
//  正在播放
//

import SwiftUI
import MediaPlayer
import UIKit

struct NowPlayingView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Theme.bg.ignoresSafeArea()
                VStack(spacing: 10) {
                    // 视频播放中：显示提示与返回全屏按钮
                    if state.currentSong?.isVideo == true {
                        VStack(spacing: 12) {
                            Image(systemName: "video.fill")
                                .font(.system(size: 44))
                                .foregroundStyle(Theme.accent)
                            Text("视频正在播放").font(.title3.bold()).foregroundStyle(.white)
                            Text(state.currentSong?.title ?? "").font(.subheadline).foregroundStyle(Theme.sub)
                            Button {
                                state.openVideoPlayerFromNowPlaying()
                            } label: {
                                Label("打开视频播放", systemImage: "rectangle.fill.on.rectangle.fill")
                                    .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                                    .padding(.horizontal, 20).padding(.vertical, 10)
                                    .background(Theme.gradient()).clipShape(Capsule())
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 260)
                        .background(Theme.card)
                        .clipShape(RoundedRectangle(cornerRadius: 18))
                        .padding(.horizontal, 20)
                    }

                    // 顶部：返回按钮 + 标题
                    HStack(spacing: 12) {
                        Button { state.backToSourceList() } label: {
                            Image(systemName: "chevron.left")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(width: 36, height: 36)
                                .background(Theme.card)
                                .clipShape(Circle())
                        }
                        HStack(spacing: 10) {
                            Image(systemName: "music.note")
                                .font(.title2)
                                .foregroundStyle(.white)
                                .frame(width: 38, height: 38)
                                .background(Theme.gradient())
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("慕音").font(.title2.bold()).foregroundStyle(.white)
                                Text("本地音乐播放器").font(.caption).foregroundStyle(Theme.sub)
                            }
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 20)

                    // 封面：按屏幕高度自适应，压缩高度让自动停止区域完整显示
                    AlbumArt(
                        title: state.currentSong?.title ?? "慕音",
                        image: state.currentSong.flatMap { state.artwork(for: $0) },
                        size: coverSize(for: geo.size.height),
                        rotating: state.isPlaying
                    )
                    .padding(.top, 2)

                    // 歌曲信息
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(state.currentSong?.title ?? "暂无歌曲")
                                .font(.title2.bold()).foregroundStyle(.white)
                            Text(state.currentSong?.artist ?? "导入音乐后开始播放")
                                .font(.subheadline).foregroundStyle(Theme.sub)
                            Text("本地文件 · \(state.currentSong?.quality ?? "—")")
                                .font(.caption2).foregroundStyle(Theme.sub.opacity(0.8))
                        }
                        Spacer()
                        Image(systemName: "heart")
                            .font(.title3)
                            .foregroundStyle(Theme.sub)
                            .frame(width: 40, height: 40)
                            .background(Theme.card)
                            .clipShape(Circle())
                    }
                    .padding(.horizontal, 24)

                    // 进度条
                    VStack(spacing: 8) {
                        Slider(value: Binding(
                            get: { state.progress },
                            set: { state.seek(to: $0) }
                        ), in: 0...1)
                        .tint(Theme.accent)
                        HStack {
                            Text(Song.formatTime(state.playedSeconds)).monospacedDigit()
                            Spacer()
                            Text(Song.formatTime(state.durationSeconds)).monospacedDigit()
                        }
                        .font(.caption)
                        .foregroundStyle(Theme.sub)
                    }
                    .padding(.horizontal, 24)

                    // 播放控制：随机与循环合并到右侧，点击切换播放模式
                    HStack(spacing: 20) {
                        Color.clear.frame(width: 46, height: 46)

                        Button { state.playPrevious() } label: {
                            Image(systemName: "backward.fill").font(.title).foregroundStyle(.white)
                        }

                        Button { state.togglePlay() } label: {
                            Image(systemName: state.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 30, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 72, height: 72)
                                .background(Theme.gradient())
                                .clipShape(Circle())
                                .shadow(color: Theme.accent.opacity(0.4), radius: 16, y: 6)
                        }

                        Button { state.playNext() } label: {
                            Image(systemName: "forward.fill").font(.title).foregroundStyle(.white)
                        }

                        // 合并模式按钮：顺序 → 随机 → 列表循环 → 单曲循环
                        Button { state.cyclePlayMode() } label: {
                            VStack(spacing: 2) {
                                Image(systemName: state.playMode.icon)
                                    .font(.system(size: 17, weight: .semibold))
                                Text(shortModeText(state.playMode))
                                    .font(.system(size: 9, weight: .medium))
                            }
                            .foregroundStyle(state.playMode == .sequential ? Theme.sub : Theme.accent)
                            .frame(width: 46, height: 46)
                            .background((state.playMode == .sequential ? Theme.card : Theme.accent.opacity(0.14)))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.vertical, 4)

                    // 音量：系统音量滑块，与手机物理音量键实时同步且调节真实生效
                    HStack(spacing: 12) {
                        Image(systemName: state.volume <= 0.01 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .foregroundStyle(Theme.sub)
                            .frame(width: 20)
                        SystemVolumeSlider()
                            .frame(height: 32)
                        Image(systemName: "speaker.fill")
                            .foregroundStyle(Theme.sub)
                            .frame(width: 20)
                    }
                    .padding(.horizontal, 24)

                    // 自动停止入口（含倒计时）
                    AutoStopBanner { state.showAutoStop = true }
                        .padding(.horizontal, 20)
                        .padding(.bottom, 20)
                }
            }
        }
    }

    /// 封面尺寸随屏幕高度自适应：大屏不超过 190，小屏最小 130，
    /// 保证自动停止区域不需要滚动就能完整显示
    private func coverSize(for height: CGFloat) -> CGFloat {
        min(190, max(130, height * 0.25))
    }

    private func shortModeText(_ mode: PlayMode) -> String {
        switch mode {
        case .sequential: return "顺序"
        case .shuffle: return "随机"
        case .loopAll: return "循环"
        case .loopOne: return "单曲"
        }
    }
}

// 系统音量滑块：直接控制手机系统音量，与音量键双向同步
private struct SystemVolumeSlider: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let view = MPVolumeView(frame: .zero)
        view.showsRouteButton = false
        view.showsVolumeSlider = true
        view.backgroundColor = .clear
        for sub in view.subviews {
            if let slider = sub as? UISlider {
                slider.minimumTrackTintColor = UIColor(hex: "7C8CFF")
                slider.maximumTrackTintColor = UIColor(hex: "2A3042")
                slider.thumbTintColor = .white
                slider.isContinuous = true
            }
        }
        return view
    }

    func updateUIView(_ uiView: MPVolumeView, context: Context) {}
}

private extension UIColor {
    convenience init(hex: String) {
        let h = hex.replacingOccurrences(of: "#", with: "")
        var rgb: UInt64 = 0
        Scanner(string: h).scanHexInt64(&rgb)
        self.init(
            red: CGFloat((rgb >> 16) & 0xFF) / 255,
            green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255,
            alpha: 1
        )
    }
}
