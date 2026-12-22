//
//  NowPlayingView.swift
//  MusicPlayer
//
//  正在播放
//

import SwiftUI

struct NowPlayingView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 18) {
                    // 顶部标题
                    HStack {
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
                        Label("本地扬声器", systemImage: "speaker.wave.2.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.green)
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(Theme.green.opacity(0.12))
                            .clipShape(Capsule())
                    }
                    .padding(.horizontal, 20)

                    // 封面：遮盖层 + 圆形光盘内部旋转
                    AlbumArt(
                        title: state.currentSong?.title ?? "慕音",
                        image: state.currentSong.flatMap { state.artwork(for: $0) },
                        size: 250,
                        rotating: state.isPlaying
                    )
                    .padding(.top, 6)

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

                    // 音量（自定义滑块，避免 ScrollView 手势抢占导致拖动无效）
                    HStack(spacing: 12) {
                        Image(systemName: state.volume <= 0.01 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .foregroundStyle(Theme.sub)
                            .frame(width: 20)
                        VolumeBar()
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

    private func shortModeText(_ mode: PlayMode) -> String {
        switch mode {
        case .sequential: return "顺序"
        case .shuffle: return "随机"
        case .loopAll: return "循环"
        case .loopOne: return "单曲"
        }
    }
}

// 高优先级手势音量滑块，保证在 ScrollView 内也能正常调节
private struct VolumeBar: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        GeometryReader { geo in
            let trackHeight: CGFloat = 6
            let knob: CGFloat = 18
            let width = max(0, geo.size.width - knob)
            let x = width * state.volume

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Theme.card2)
                    .frame(height: trackHeight)
                Capsule()
                    .fill(Theme.gradient())
                    .frame(width: max(trackHeight, x + knob / 2), height: trackHeight)
                Circle()
                    .fill(Color.white)
                    .frame(width: knob, height: knob)
                    .offset(x: x)
                    .shadow(color: .black.opacity(0.45), radius: 4, y: 1)
            }
            .frame(height: 28)
            .contentShape(Rectangle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let ratio = Double(value.location.x / max(1, width))
                        state.setVolume(ratio)
                    }
            )
        }
        .frame(height: 28)
    }
}
