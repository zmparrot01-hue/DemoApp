//
//  ContentView.swift
//  MusicPlayer
//
//  四项标签栏 + 自动停止页 + 全局提示
//

import SwiftUI

struct ContentView: View {
    @EnvironmentObject var state: AppState

    init() {
        // 固定 TabBar 背景色，避免上下滑动时变白
        let appearance = UITabBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = UIColor(Color(hex: "0B0D14"))
        UITabBar.appearance().standardAppearance = appearance
        UITabBar.appearance().scrollEdgeAppearance = appearance
    }

    var body: some View {
        TabView(selection: $state.selectedTab) {
            NowPlayingView()
                .tabItem { Label("正在播放", systemImage: "music.note") }
                .tag(0)
            QueueView()
                .tabItem { Label("播放队列", systemImage: "list.bullet") }
                .tag(1)
            CategoriesView()
                .tabItem { Label("音乐分类", systemImage: "folder") }
                .tag(2)
            UploadView()
                .tabItem { Label("音乐导入", systemImage: "square.and.arrow.up") }
                .tag(3)
        }
        .tint(Theme.accent)
        .fullScreenCover(isPresented: $state.showAutoStop) {
            AutoStopView()
                .environmentObject(state)
        }
        .overlay(alignment: .top) {
            if !state.toastMessage.isEmpty {
                Text(state.toastMessage)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(Theme.card2)
                    .clipShape(Capsule())
                    .shadow(radius: 8)
                    .padding(.top, 50)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .onAppear {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                            withAnimation { state.toastMessage = "" }
                        }
                    }
            }
        }
        .animation(.easeInOut, value: state.toastMessage)
    }
}
