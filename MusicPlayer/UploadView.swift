//
//  UploadView.swift
//  MusicPlayer
//
//  局域网音乐上传（未进入 / 已进入两态）
//

import SwiftUI
import UniformTypeIdentifiers

struct UploadView: View {
    @EnvironmentObject var state: AppState
    @State private var showFilePicker = false
    @State private var copied = false

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 16) {
                    // 顶部
                    HStack(alignment: .lastTextBaseline) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("局域网音乐上传").font(.title2.bold()).foregroundStyle(.white)
                            Text("同一 Wi-Fi 下从电脑浏览器上传")
                                .font(.caption).foregroundStyle(Theme.sub)
                        }
                        Spacer()
                        Label("已连接", systemImage: "wifi")
                            .font(.caption.weight(.semibold)).foregroundStyle(Theme.green)
                    }

                    // 三步进度
                    VStack(spacing: 14) {
                        stepRow(step: 1, title: "新建分类",
                                status: "已完成", done: true)
                        stepRow(step: 2, title: "进入分类",
                                status: state.hasEnteredCategory ? "已完成" : "待完成",
                                done: state.hasEnteredCategory)
                        stepRow(step: 3, title: "上传音乐",
                                status: state.hasEnteredCategory ? "可上传" : "未解锁",
                                done: state.hasEnteredCategory)
                    }
                    .padding(16)
                    .background(Theme.card)
                    .clipShape(RoundedRectangle(cornerRadius: 14))

                    // 当前分类
                    HStack(spacing: 10) {
                        Image(systemName: "folder").foregroundStyle(state.hasEnteredCategory ? Theme.accent : Theme.sub)
                        Text("当前分类").font(.subheadline).foregroundStyle(Theme.sub)
                        Spacer()
                        Text(state.currentCategory?.name ?? "尚未进入分类")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                        Text(state.hasEnteredCategory ? "已进入" : "未进入")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(state.hasEnteredCategory ? Theme.green : Theme.sub)
                    }
                    .padding(14)
                    .background(Theme.card)
                    .clipShape(RoundedRectangle(cornerRadius: 12))

                    // 上传区（锁定 / 解锁）
                    if state.hasEnteredCategory {
                        unlockedUploadArea
                    } else {
                        lockedUploadArea
                    }

                    // 局域网地址
                    HStack(spacing: 10) {
                        Image(systemName: "network").foregroundStyle(Theme.sub)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("局域网地址").font(.caption).foregroundStyle(Theme.sub)
                            Text(state.lanAddress).font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.accent)
                        }
                        Spacer()
                        Button {
                            UIPasteboard.general.string = state.lanAddress
                            copied = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                        } label: {
                            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                                .foregroundStyle(Theme.sub)
                        }
                    }
                    .padding(14)
                    .background(Theme.card)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 20)
            }
        }
        .sheet(isPresented: $showFilePicker) {
            MusicFilePicker { urls in
                let songs = urls.map { url in
                    Song(title: url.deletingPathExtension().lastPathComponent,
                         artist: "本地导入", duration: 0,
                         quality: "本地文件", fileName: url.lastPathComponent)
                }
                if let cid = state.currentCategoryId {
                    state.addSongs(songs, to: cid)
                }
            }
        }
    }

    // 未进入分类：锁定
    private var lockedUploadArea: some View {
        VStack(spacing: 14) {
            Image(systemName: "lock.circle.fill")
                .font(.system(size: 46)).foregroundStyle(Theme.sub.opacity(0.7))
            Text("上传区已锁定").font(.headline).foregroundStyle(.white)
            Text("请先新建分类并进入分类").font(.subheadline).foregroundStyle(Theme.sub)
            Button { } label: {
                Text("上传音乐").font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.sub)
                    .padding(.horizontal, 20).padding(.vertical, 10)
                    .background(Theme.card2).clipShape(Capsule())
            }.disabled(true)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
        .background(Theme.card.opacity(0.5))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(Theme.sub.opacity(0.2), style: StrokeStyle(lineWidth: 1, dash: [5]))
        )
    }

    // 已进入分类：可用
    private var unlockedUploadArea: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "folder.fill").foregroundStyle(Theme.accent)
                Text("上传到当前分类").font(.subheadline).foregroundStyle(Theme.sub)
                Spacer()
                Text(state.currentCategory?.name ?? "")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                Text("已进入").font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.green)
            }

            Button { showFilePicker = true } label: {
                VStack(spacing: 10) {
                    Image(systemName: "icloud.and.arrow.up")
                        .font(.system(size: 40)).foregroundStyle(Theme.accent)
                    Text("拖放音乐文件到此处").font(.headline).foregroundStyle(.white)
                    Text("或点击选择文件 · 支持 MP3 / FLAC / WAV")
                        .font(.caption).foregroundStyle(Theme.sub)
                    Text("选择音乐文件").font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18).padding(.vertical, 9)
                        .background(Theme.gradient()).clipShape(Capsule())
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 26)
            }
            .buttonStyle(.plain)
            .background(Theme.card2.opacity(0.4))
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(Theme.accent.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [6]))
            )

            Text("上传后自动归入「\(state.currentCategory?.name ?? "")」")
                .font(.caption).foregroundStyle(Theme.sub)
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.green)
                Text("已进入「\(state.currentCategory?.name ?? "")」，上传已解锁")
                    .font(.caption).foregroundStyle(Theme.green)
            }
        }
        .padding(16)
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private func stepRow(step: Int, title: String, status: String, done: Bool) -> some View {
        HStack(spacing: 12) {
            ZStack {
                if done {
                    Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(.white)
                } else {
                    Text("\(step)").font(.caption.weight(.bold)).foregroundStyle(Theme.sub)
                }
            }
            .frame(width: 24, height: 24)
            .background(done ? Theme.green : Theme.card2)
            .clipShape(Circle())
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
            Spacer()
            Text(status).font(.caption.weight(.semibold))
                .foregroundStyle(done ? Theme.green : Theme.sub)
        }
    }
}

// 音乐文件选择器（本地导入，模拟上传）
struct MusicFilePicker: UIViewControllerRepresentable {
    let onPick: ([URL]) -> Void
    @Environment(\.dismiss) var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let types: [UTType] = [UTType.mp3, UTType.audio]
        let vc = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        vc.allowsMultipleSelection = true
        vc.delegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    class Coordinator: NSObject, UIDocumentPickerDelegate {
        let parent: MusicFilePicker
        init(_ parent: MusicFilePicker) { self.parent = parent }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            parent.onPick(urls)
            parent.dismiss()
        }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            parent.dismiss()
        }
    }
}
