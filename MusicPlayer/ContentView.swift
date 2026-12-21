//
//  ContentView.swift
//  MusicPlayer
//
//  四项标签栏 + 自动停止页呈现
//

import SwiftUI

struct ContentView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        TabView {
            NowPlayingView()
                .tabItem {
                    Label("正在播放", systemImage: "music.note")
                }
            QueueView()
                .tabItem {
                    Label("播放队列", systemImage: "list.bullet")
                }
            CategoriesView()
                .tabItem {
                    Label("音乐分类", systemImage: "folder")
                }
            UploadView()
                .tabItem {
                    Label("局域网上传", systemImage: "square.and.arrow.up")
                }
        }
        .tint(Theme.accent)
        .fullScreenCover(isPresented: $state.showAutoStop) {
            AutoStopView()
                .environmentObject(state)
        }
    }
}
