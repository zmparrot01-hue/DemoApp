//
//  AutoStopView.swift
//  MusicPlayer
//
//  自动停止（从正在播放进入的独立页面）
//

import SwiftUI

struct AutoStopView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) var dismiss

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 20) {
                    // 顶部返回 + 标题
                    HStack(spacing: 12) {
                        Button { dismiss() } label: {
                            Image(systemName: "chevron.left")
                                .font(.title3.weight(.semibold)).foregroundStyle(.white)
                                .frame(width: 36, height: 36)
                                .background(Theme.card).clipShape(Circle())
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("自动停止").font(.title2.bold()).foregroundStyle(.white)
                            Text("到点自动暂停 · 不关闭应用").font(.caption).foregroundStyle(Theme.sub)
                        }
                        Spacer()
                    }

                    // 当前设定卡片
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Label("当前设定", systemImage: "timer")
                                .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.sub)
                            Spacer()
                            Text(state.autoStop.enabled ? "已设定" : "未设定")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(state.autoStop.enabled ? Theme.green : Theme.sub)
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .background((state.autoStop.enabled ? Theme.green : Theme.sub).opacity(0.12))
                                .clipShape(Capsule())
                        }
                        HStack(alignment: .lastTextBaseline, spacing: 6) {
                            Text("\(state.autoStop.enabled ? state.autoStop.hours : state.customHours)")
                                .font(.system(size: 44, weight: .bold)).foregroundStyle(.white)
                            Text("小时后停止播放")
                                .font(.title3).foregroundStyle(.white)
                        }
                        if state.autoStop.enabled {
                            // 停止时间 + 动态倒计时
                            HStack(spacing: 8) {
                                Text("将于 \(state.stopTimeText) 停止")
                                Text("·")
                                Text("剩余 \(Song.countdownText(state.remainingSeconds))")
                                    .monospacedDigit()
                                    .foregroundStyle(Theme.green)
                            }
                            .font(.subheadline).foregroundStyle(Theme.sub)
                        } else {
                            Text("尚未设定自动停止")
                                .font(.subheadline).foregroundStyle(Theme.sub)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
                    .background(Theme.card)
                    .clipShape(RoundedRectangle(cornerRadius: 16))

                    // 快速设置
                    VStack(alignment: .leading, spacing: 10) {
                        Text("快速设置").font(.headline).foregroundStyle(.white)
                        HStack(spacing: 12) {
                            quickButton(hours: 1)
                            quickButton(hours: 2)
                        }
                    }

                    // 自定义时长
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("自定义时长").font(.headline).foregroundStyle(.white)
                                Text("每次 +1 小时").font(.caption).foregroundStyle(Theme.sub)
                            }
                            Spacer()
                            HStack(spacing: 14) {
                                Button { if state.customHours > 1 { state.customHours -= 1 } } label: {
                                    Image(systemName: "minus")
                                        .font(.headline).foregroundStyle(.white)
                                        .frame(width: 36, height: 36)
                                        .background(Theme.card2).clipShape(Circle())
                                }
                                Text("\(state.customHours) 小时")
                                    .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                                    .frame(minWidth: 62)
                                Button { state.customHours += 1 } label: {
                                    Image(systemName: "plus")
                                        .font(.headline).foregroundStyle(.white)
                                        .frame(width: 36, height: 36)
                                        .background(Theme.gradient()).clipShape(Circle())
                                }
                            }
                        }
                        .padding(16)
                        .background(Theme.card)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                    }

                    // 应用按钮
                    Button { state.applyAutoStop(hours: state.customHours) } label: {
                        HStack {
                            Image(systemName: "timer")
                            Text("应用 \(state.customHours) 小时后停止")
                        }
                        .font(.headline).foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(Theme.gradient())
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                    }

                    // 已设定提示
                    if state.autoStop.enabled {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.green)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("当前已设定：\(state.stopTimeText) 停止播放")
                                    .font(.subheadline).foregroundStyle(Theme.green)
                                Text("剩余 \(Song.countdownText(state.remainingSeconds))")
                                    .font(.caption).monospacedDigit().foregroundStyle(Theme.green.opacity(0.8))
                            }
                            Spacer()
                            Button("取消") { state.cancelAutoStop() }
                                .font(.caption).foregroundStyle(Theme.sub)
                        }
                        .padding(14)
                        .background(Theme.green.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }

                    // 说明
                    VStack(alignment: .leading, spacing: 6) {
                        Label("计时如何生效", systemImage: "info.circle")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.sub)
                        Text("从点击「应用」起开始计时；到点后只暂停播放，应用不会关闭。")
                            .font(.caption).foregroundStyle(Theme.sub.opacity(0.85))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(Theme.card.opacity(0.6))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 24)
            }
        }
    }

    private func quickButton(hours: Int) -> some View {
        Button { state.applyAutoStop(hours: hours) } label: {
            VStack(spacing: 4) {
                Text("\(hours) 小时").font(.headline).foregroundStyle(.white)
                Text("\(state.clockText(hoursFromNow: hours)) 停止")
                    .font(.caption).foregroundStyle(Theme.sub)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
    }
}
