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

// 圆形挖孔遮盖层：只露出光盘大小的封面，其余方形区域被遮盖
private struct DiscCutout: Shape {
    var radius: CGFloat
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.addRect(rect)
        p.addEllipse(in: CGRect(x: rect.midX - radius,
                                y: rect.midY - radius,
                                width: radius * 2,
                                height: radius * 2))
        return p
    }
}

// 专辑封面：真实封面优先，否则默认唱片；
// 方形外层有遮盖层，只显示圆形光盘，封面在光盘内部缓慢旋转
struct AlbumArt: View {
    let title: String
    var image: UIImage? = nil
    var size: CGFloat = 220
    var rotating: Bool = false

    private var disc: CGFloat { size * 0.76 }

    var body: some View {
        ZStack {
            // 容器底色
            Theme.bg

            // 光盘底座（静止）
            Circle()
                .fill(Color(hex: "121522"))
                .frame(width: disc + 12, height: disc + 12)
                .shadow(color: Color(hex: "6A4AC8").opacity(0.28), radius: 22, y: 8)

            // 旋转的封面内容，裁剪成圆形光盘
            ZStack {
                if let img = image {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(width: disc, height: disc)
                } else {
                    defaultArt
                }
            }
            .frame(width: disc, height: disc)
            .clipShape(Circle())
            .rotationEffect(.degrees(rotating ? 360 : 0))
            .animation(
                rotating ? Animation.linear(duration: 18).repeatForever(autoreverses: false) : nil,
                value: rotating
            )

            // 遮盖层：遮住光盘以外的区域，只留圆形光盘可见
            DiscCutout(radius: disc / 2)
                .fill(Theme.bg, style: FillStyle(eoFill: true))

            // 只有没有真实封面时才叠加唱片纹路与中心轴孔；
            // 有封面时完整展示封面，不做任何遮挡
            if image == nil {
                ZStack {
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
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.06))
    }

    private var defaultArt: some View {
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
        }
        .frame(width: disc, height: disc)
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
