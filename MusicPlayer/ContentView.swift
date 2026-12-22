//
//  ContentView.swift
//  MusicPlayer
//
//  三项标签栏 + 全屏视频播放 + 自动停止页 + 全局提示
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
            CategoriesView()
                .tabItem { Label("媒体分类", systemImage: "folder") }
                .tag(2)
            UploadView()
                .tabItem { Label("音乐导入", systemImage: "square.and.arrow.up") }
                .tag(3)
        }
        .tint(Theme.accent)
        .fullScreenCover(isPresented: $state.showVideoPlayer, onDismiss: {
            // 系统手势下滑关闭视频页时不会走 VideoPlayerView.close()，
            // 必须在这里兜底真实停止视频引擎，避免音频残留后台继续播放。
            // 若当前媒体已切成音频（视频播完自动下一首），则不误伤音频引擎。
            if state.currentSong?.isVideo == true,
               let engine = state.videoEngine, !engine.isAudio {
                state.closeVideoPlayer()
            }
            // 手势关闭同样要恢复 App 全局竖屏
            OrientationLock.shared.isVideoFullScreen = false
            OrientationLock.shared.apply()
        }) {
            if let engine = state.videoEngine {
                VideoPlayerView(engine: engine)
                    .environmentObject(state)
                    // 引擎实例变化时强制重建整页，保证 VideoRenderContainer 重新 attach 新引擎。
                    // 否则「下一部/上一部」切换后旧视图被复用，新引擎画面无法显示。
                    .id(engine.id)
            } else {
                ZStack {
                    Theme.bg.ignoresSafeArea()
                    VStack(spacing: 12) {
                        ProgressView().tint(Theme.accent)
                        Text("正在准备视频播放…").font(.caption).foregroundStyle(Theme.sub)
                    }
                }
            }
        }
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
