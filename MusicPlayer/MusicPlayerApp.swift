//
//  MusicPlayerApp.swift
//  MusicPlayer
//
//  App 入口
//

import SwiftUI

@main
struct MusicPlayerApp: App {
    @StateObject private var state = AppState()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(state)
        }
    }
}
