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

                    // 封面（真实封面 + 播放旋转）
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

                    // 播放控制
                    HStack(spacing: 24) {
                        // 随机（可切换）
                        Button { state.toggleShuffle() } label: {
                            Image(systemName: "shuffle")
                                .font(.title3)
                                .foregroundStyle(state.isShuffle ? Theme.accent : Theme.sub)
                        }
                        // 上一曲
                        Button { state.playPrevious() } label: {
                            Image(systemName: "backward.fill").font(.title).foregroundStyle(.white)
                        }
                        // 播放 / 暂停
                        Button { state.togglePlay() } label: {
                            Image(systemName: state.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 30, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 72, height: 72)
                                .background(Theme.gradient())
                                .clipShape(Circle())
                                .shadow(color: Theme.accent.opacity(0.4), radius: 16, y: 6)
                        }
                        // 下一曲
                        Button { state.playNext() } label: {
                            Image(systemName: "forward.fill").font(.title).foregroundStyle(.white)
                        }
                        // 循环（off / all / one）
                        Button { state.cycleRepeat() } label: {
                            ZStack(alignment: .bottomTrailing) {
                                Image(systemName: "repeat")
                                    .font(.title3)
                                    .foregroundStyle(state.repeatMode == .off ? Theme.sub : Theme.accent)
                                if state.repeatMode == .one {
                                    Text("1")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(Theme.accent)
                                        .offset(x: 6, y: 6)
                                }
                            }
                            .frame(width: 30, height: 30)
                        }
                    }
                    .padding(.vertical, 4)

                    // 音量
                    HStack(spacing: 12) {
                        Image(systemName: "speaker.wave.2.fill").foregroundStyle(Theme.sub)
                        Slider(value: Binding(
                            get: { state.volume },
                            set: { state.setVolume($0) }
                        ), in: 0...1).tint(Theme.accent)
                        Image(systemName: "speaker.fill").foregroundStyle(Theme.sub)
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
}
