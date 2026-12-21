//
//  Theme.swift
//  MusicPlayer
//
//  深色主题与通用组件
//

import SwiftUI

enum Theme {
    static let bg = Color(hex: "0B0D14")
    static let card = Color(hex: "161A26")
    static let card2 = Color(hex: "1D2231")
    static let accent = Color(hex: "7C8CFF")
    static let accent2 = Color(hex: "B06CFF")
    static let text = Color.white
    static let sub = Color(hex: "8A90A6")
    static let green = Color(hex: "4AD9A4")

    static func gradient() -> LinearGradient {
        LinearGradient(colors: [accent, accent2], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

extension Color {
    init(hex: String) {
        let h = hex.replacingOccurrences(of: "#", with: "")
        var rgb: UInt64 = 0
        Scanner(string: h).scanHexInt64(&rgb)
        self.init(
            red: Double((rgb >> 16) & 0xFF) / 255,
            green: Double((rgb >> 8) & 0xFF) / 255,
            blue: Double(rgb & 0xFF) / 255
        )
    }
}

// 专辑封面：蓝紫渐变 + 唱片盘 + 星点（模拟设计稿「夜航星图」）
struct AlbumArt: View {
    let title: String
    var size: CGFloat = 220

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: "3B4A9C"), Color(hex: "5B3A8C"), Color(hex: "1B1E3A")],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            ForEach(0..<26, id: \.self) { i in
                Circle()
                    .fill(Color.white.opacity(Double(i % 4 + 1) * 0.10))
                    .frame(width: i % 3 == 0 ? 3 : 2)
                    .offset(x: starX(i), y: starY(i))
            }
            // 唱片
            ZStack {
                Circle().fill(Color.black.opacity(0.85))
                Circle().stroke(Color.white.opacity(0.12), lineWidth: 1).scaleEffect(0.92)
                Circle().stroke(Color.white.opacity(0.08), lineWidth: 1).scaleEffect(0.78)
                Circle().stroke(Color.white.opacity(0.08), lineWidth: 1).scaleEffect(0.64)
                Circle().fill(
                    LinearGradient(colors: [Color(hex: "FF6B8B"), Color(hex: "C13B8A")],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                ).scaleEffect(0.34)
                Circle().fill(Color.black).scaleEffect(0.06)
            }
            .frame(width: size * 0.62, height: size * 0.62)
            .shadow(color: .black.opacity(0.5), radius: 12, y: 6)
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.06))
        .shadow(color: Color(hex: "6A4AC8").opacity(0.3), radius: 24, y: 10)
    }

    private func starX(_ i: Int) -> CGFloat {
        let v = Double((i * 37) % 100) / 100 - 0.5
        return v * size * 0.82
    }
    private func starY(_ i: Int) -> CGFloat {
        let v = Double((i * 61) % 100) / 100 - 0.5
        return v * size * 0.82
    }
}

// 自动停止状态快捷条（正在播放 / 播放队列共用）
struct AutoStopBanner: View {
    @EnvironmentObject var state: AppState
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                Image(systemName: "timer")
                    .font(.title3)
                    .foregroundStyle(state.autoStop.enabled ? Theme.green : Theme.sub)
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.autoStop.enabled ? "自动停止 · 已设定" : "自动停止 · 未设定")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                    if state.autoStop.enabled {
                        Text("\(state.autoStop.hours) 小时后 · \(state.stopTimeText) 停止播放")
                            .font(.caption)
                            .foregroundStyle(Theme.sub)
                    } else {
                        Text("点此设置到点自动暂停")
                            .font(.caption)
                            .foregroundStyle(Theme.sub)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.sub)
            }
            .padding(14)
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }
}
