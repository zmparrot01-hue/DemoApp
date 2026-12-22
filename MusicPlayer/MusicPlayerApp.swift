//
//  MusicPlayerApp.swift
//  MusicPlayer
//
//  App 入口
//

import SwiftUI
import UIKit

/// 方向锁：App 全局固定竖屏，仅视频全屏播放页临时放行横屏。
/// Info.plist 已全局只声明竖屏；AppDelegate 依据 isVideoFullScreen 动态返回支持方向。
final class OrientationLock: ObservableObject {
    static let shared = OrientationLock()
    @Published var isVideoFullScreen: Bool = false

    /// 请求系统刷新可用方向：进入视频页调 true 并请求横屏；退出调 false 并强制回竖屏
    func apply() {
        DispatchQueue.main.async {
            guard #available(iOS 16.0, *),
                  let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene else {
                // iOS 15 及更早：KVO 方式兜底
                let value = self.isVideoFullScreen ? UIInterfaceOrientation.landscapeRight.rawValue
                                                   : UIInterfaceOrientation.portrait.rawValue
                UIDevice.current.setValue(value, forKey: "orientation")
                return
            }
            let mask: UIInterfaceOrientationMask = self.isVideoFullScreen ? .allButUpsideDown : .portrait
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask))
            scene.windows.first?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        }
    }
}

/// AppDelegate：动态决定支持的界面方向
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        OrientationLock.shared.isVideoFullScreen ? .allButUpsideDown : .portrait
    }
}

@main
struct MusicPlayerApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var state = AppState()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(state)
        }
    }
}
