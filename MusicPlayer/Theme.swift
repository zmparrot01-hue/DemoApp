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
    static let red = Color(hex: "FF5A6E")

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

// 专辑封面：有封面则显示旋转的圆形封面，无封面则显示旋转光盘，二者严格二选一
struct AlbumArt: View {
    let title: String
    var image: UIImage? = nil
    var size: CGFloat = 220
    var rotating: Bool = false

    private var disc: CGFloat { size * 0.76 }

    var body: some View {
        // 单一旋转层：有封面只显示圆形封面，无封面只显示旋转光盘，二者严格二选一、绝不重叠。
        // 用 .id 绑定是否有封面，确保封面状态切换时重建动画层，避免「一会封面一会光盘」的残影。
        ZStack {
            if let img = image {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
                    .frame(width: disc, height: disc)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(Color.white.opacity(0.14), lineWidth: 1))
            } else {
                rotatingDisc
            }
        }
        .frame(width: disc, height: disc)
        .id(image == nil ? "disc" : "cover")   // 封面状态变化时重置旋转层
        .rotationEffect(.degrees(rotating ? 360 : 0))
        .animation(
            rotating ? Animation.linear(duration: 18).repeatForever(autoreverses: false) : nil,
            value: rotating
        )
        .frame(width: size, height: size)
        .background(Theme.bg)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.06))
    }

    /// 无封面时的旋转光盘（渐变底 + 纹路 + 中心轴孔，一次性合成，不与封面叠加）
    private var rotatingDisc: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: "3B4A9C"), Color(hex: "5B3A8C"), Color(hex: "1B1E3A")],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            ForEach(0..<26, id: \.self) { i in
                Circle()
                    .fill(Color.white.opacity(Double(i % 4 + 1) * 0.12))
                    .frame(width: i % 3 == 0 ? 3 : 2)
                    .offset(x: starX(i), y: starY(i))
            }
            Circle().fill(
                LinearGradient(colors: [Color(hex: "FF6B8B").opacity(0.55), Color(hex: "C13B8A").opacity(0.45)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            ).scaleEffect(0.55)
            Image(systemName: "music.note")
                .font(.system(size: disc * 0.20, weight: .light))
                .foregroundStyle(.white.opacity(0.85))
                .offset(x: disc * 0.04, y: -disc * 0.05)

            // 唱片纹路与中心轴孔
            Circle().stroke(Color.white.opacity(0.16), lineWidth: 1.2)
            Circle().stroke(Color.white.opacity(0.09), lineWidth: 1).scaleEffect(0.94)
            Circle().stroke(Color.white.opacity(0.07), lineWidth: 1).scaleEffect(0.84)
            Circle().stroke(Color.white.opacity(0.07), lineWidth: 1).scaleEffect(0.74)
            Circle().stroke(Color.white.opacity(0.06), lineWidth: 1).scaleEffect(0.64)
            Circle().fill(Color(hex: "0B0D14")).frame(width: disc * 0.17, height: disc * 0.17)
            Circle().stroke(Color.white.opacity(0.18), lineWidth: 1)
                .frame(width: disc * 0.17, height: disc * 0.17)
            Circle().fill(Color(hex: "3A4160")).frame(width: disc * 0.055, height: disc * 0.055)
        }
        .frame(width: disc, height: disc)
        .clipShape(Circle())
    }

    private func starX(_ i: Int) -> CGFloat {
        let v = Double((i * 37) % 100) / 100 - 0.5
        return v * disc * 0.82
    }
    private func starY(_ i: Int) -> CGFloat {
        let v = Double((i * 61) % 100) / 100 - 0.5
        return v * disc * 0.82
    }
}

// 自动停止状态快捷条（正在播放使用）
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
                        HStack(spacing: 6) {
                            Text("\(state.stopTimeText) 停止播放")
                            Text("·")
                            Text("剩余 \(Song.countdownText(state.remainingSeconds))")
                                .monospacedDigit()
                        }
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
