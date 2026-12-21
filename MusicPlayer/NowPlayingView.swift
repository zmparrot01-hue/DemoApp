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

                    // 封面
                    AlbumArt(title: state.currentSong?.title ?? "慕音", size: 250)
                        .padding(.top, 6)

                    // 歌曲信息
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(state.currentSong?.title ?? "未选择歌曲")
                                .font(.title2.bold()).foregroundStyle(.white)
                            Text(state.currentSong?.artist ?? "")
                                .font(.subheadline).foregroundStyle(Theme.sub)
                            Text("本地文件 · \(state.currentSong?.quality ?? "FLAC · 24bit / 96kHz")")
                                .font(.caption2).foregroundStyle(Theme.sub.opacity(0.8))
                        }
                        Spacer()
                        Button { } label: {
                            Image(systemName: "heart")
                                .font(.title3)
                                .foregroundStyle(Theme.sub)
                                .frame(width: 40, height: 40)
                                .background(Theme.card)
                                .clipShape(Circle())
                        }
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
                            Text(Song.formatTime(state.playedSeconds)).foregroundStyle(Theme.sub)
                            Spacer()
                            Text(state.currentSong?.durationText ?? "00:00").foregroundStyle(Theme.sub)
                        }
                        .font(.caption.monospacedDigit())
                    }
                    .padding(.horizontal, 24)

                    // 播放控制
                    HStack(spacing: 26) {
                        Button { state.isShuffle.toggle() } label: {
                            Image(systemName: "shuffle")
                                .font(.title3)
                                .foregroundStyle(state.isShuffle ? Theme.accent : Theme.sub)
                        }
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
                        Button { } label: {
                            Image(systemName: "repeat")
                                .font(.title3).foregroundStyle(Theme.sub)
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
                        Image(systemName: "ellipsis").foregroundStyle(Theme.sub)
                    }
                    .padding(.horizontal, 24)

                    // 自动停止入口
                    AutoStopBanner { state.showAutoStop = true }
                        .padding(.horizontal, 20)
                        .padding(.bottom, 20)
                }
            }
        }
    }
}
