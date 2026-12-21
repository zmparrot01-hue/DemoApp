//
//  QueueView.swift
//  MusicPlayer
//
//  播放队列
//

import SwiftUI

struct QueueView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            VStack(spacing: 0) {
                // 顶部
                HStack(alignment: .lastTextBaseline) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("播放队列").font(.title2.bold()).foregroundStyle(.white)
                        Text("\(state.currentCategory?.name ?? "未进入分类") · \(state.currentSongs.count) 首歌曲")
                            .font(.caption).foregroundStyle(Theme.sub)
                    }
                    Spacer()
                    Button { state.isShuffle.toggle() } label: {
                        Label("随机播放", systemImage: "shuffle")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(state.isShuffle ? .white : Theme.accent)
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(state.isShuffle ? AnyShapeStyle(Theme.gradient()) : AnyShapeStyle(Theme.card2))
                            .clipShape(Capsule())
                    }
                }
                .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 12)

                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(Array(state.currentSongs.enumerated()), id: \.element.id) { idx, song in
                            SongRow(song: song, index: idx + 1,
                                    isCurrent: state.currentSong?.id == song.id)
                                .onTapGesture { state.play(song) }
                        }
                        if state.currentSongs.isEmpty {
                            Text("当前分类还没有歌曲").foregroundStyle(Theme.sub)
                                .frame(maxWidth: .infinity).padding(.vertical, 40)
                        }

                        // 查看全部
                        Button { } label: {
                            HStack {
                                Text("查看全部 \(state.currentSongs.count) 首歌曲")
                                Image(systemName: "chevron.down")
                            }
                            .font(.subheadline).foregroundStyle(Theme.sub)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Theme.card)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        }.padding(.top, 4)

                        // 自动停止快捷条
                        AutoStopBanner { state.showAutoStop = true }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 16)
                }

                // 底部迷你播放器
                if let song = state.currentSong {
                    HStack(spacing: 12) {
                        AlbumArt(title: song.title, size: 46)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(song.title).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                            Text(song.artist).font(.caption).foregroundStyle(Theme.sub)
                        }
                        Spacer()
                        Button { state.togglePlay() } label: {
                            Image(systemName: state.isPlaying ? "pause.fill" : "play.fill")
                                .foregroundStyle(.white).font(.title3)
                        }
                    }
                    .padding(12)
                    .background(Theme.card)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .padding(.horizontal, 20).padding(.bottom, 8)
                }
            }
        }
    }
}

private struct SongRow: View {
    let song: Song
    let index: Int
    let isCurrent: Bool

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                if isCurrent {
                    Image(systemName: "waveform.path.ecg").foregroundStyle(Theme.accent)
                } else {
                    Text(String(format: "%02d", index)).font(.caption.monospacedDigit())
                        .foregroundStyle(Theme.sub)
                }
            }
            .frame(width: 24)
            AlbumArt(title: song.title, size: 44)
            VStack(alignment: .leading, spacing: 3) {
                Text(song.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(isCurrent ? Theme.accent : .white)
                Text(song.artist).font(.caption).foregroundStyle(Theme.sub)
            }
            Spacer()
            Text(song.durationText).font(.caption.monospacedDigit()).foregroundStyle(Theme.sub)
            Button { } label: {
                Image(systemName: "ellipsis").foregroundStyle(Theme.sub).font(.caption)
            }
        }
        .padding(12)
        .background(isCurrent ? Theme.accent.opacity(0.12) : Theme.card)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(isCurrent ? Theme.accent.opacity(0.5) : .clear, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}
