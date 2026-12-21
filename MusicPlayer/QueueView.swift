//
//  QueueView.swift
//  MusicPlayer
//
//  播放队列：默认显示全部音乐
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
                        Text("全部音乐 · \(state.allSongs.count) 首歌曲")
                            .font(.caption).foregroundStyle(Theme.sub)
                    }
                    Spacer()
                }
                .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 12)

                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(Array(state.allSongs.enumerated()), id: \.element.id) { idx, song in
                            SongRow(song: song, index: idx + 1,
                                    isCurrent: state.currentSong?.id == song.id,
                                    image: state.artwork(for: song))
                                .contentShape(Rectangle())
                                .onTapGesture { state.play(song) }
                        }
                        if state.allSongs.isEmpty {
                            VStack(spacing: 12) {
                                Image(systemName: "music.note.list")
                                    .font(.system(size: 44)).foregroundStyle(Theme.sub.opacity(0.6))
                                Text("还没有音乐").font(.headline).foregroundStyle(.white)
                                Text("前往「音乐导入」上传歌曲后即可播放")
                                    .font(.caption).foregroundStyle(Theme.sub)
                            }
                            .frame(maxWidth: .infinity).padding(.vertical, 60)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 16)
                }

                // 底部迷你播放器
                if let song = state.currentSong {
                    HStack(spacing: 12) {
                        AlbumArt(title: song.title, image: state.artwork(for: song), size: 46,
                                 rotating: state.isPlaying)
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
    let image: UIImage?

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
            AlbumArt(title: song.title, image: image, size: 44)
            VStack(alignment: .leading, spacing: 3) {
                Text(song.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(isCurrent ? Theme.accent : .white)
                Text(song.artist).font(.caption).foregroundStyle(Theme.sub)
            }
            Spacer()
            Text(song.durationText).font(.caption.monospacedDigit()).foregroundStyle(Theme.sub)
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
