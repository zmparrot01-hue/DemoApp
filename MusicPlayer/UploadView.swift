//
//  UploadView.swift
//  MusicPlayer
//
//  音乐导入：局域网上传服务 + 本地文件导入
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
                            Text("音乐导入").font(.title2.bold()).foregroundStyle(.white)
                            Text("同一 Wi-Fi 下从电脑浏览器上传")
                                .font(.caption).foregroundStyle(Theme.sub)
                        }
                        Spacer()
                        Label(state.lanServer.isRunning ? "服务已开启" : "服务未开启",
                              systemImage: state.lanServer.isRunning ? "wifi" : "wifi.slash")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(state.lanServer.isRunning ? Theme.green : Theme.sub)
                    }

                    // 未创建 / 未进入分类时的锁定提示
                    if !state.hasImportableCategory {
                        VStack(spacing: 10) {
                            HStack(spacing: 10) {
                                Image(systemName: "lock.fill").foregroundStyle(Theme.accent)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("请先新建并进入本地分类").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                                    Text("WebDAV 分类无法上传，请选择本地分类后再开启上传服务")
                                        .font(.caption).foregroundStyle(Theme.sub)
                                }
                                Spacer()
                            }
                            Button {
                                state.selectedTab = 2
                            } label: {
                                Text("去新建分类")
                                    .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                                    .frame(maxWidth: .infinity).padding(.vertical, 10)
                                    .background(Theme.gradient()).clipShape(RoundedRectangle(cornerRadius: 10))
                            }
                        }
                        .padding(14)
                        .background(Theme.card2)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }

                    // 当前分类（点击切换）
                    Button { state.showCategoryPickerForImport = true } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "folder.fill").foregroundStyle(state.hasImportableCategory ? Theme.accent : Theme.sub)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("当前分类 · 点击切换").font(.caption).foregroundStyle(Theme.sub)
                                Text(state.currentCategory?.name ?? "尚未选择分类")
                                    .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(Theme.sub)
                        }
                        .padding(14)
                        .background(Theme.card)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)

                    // 局域网服务卡片
                    VStack(spacing: 14) {
                        HStack {
                            Image(systemName: "server.rack").foregroundStyle(Theme.accent)
                            Text("局域网上传服务").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                            Spacer()
                            if state.lanServer.isRunning {
                                Circle().fill(Theme.green).frame(width: 8, height: 8)
                            }
                        }

                        // 动态局域网地址
                        HStack(spacing: 10) {
                            Image(systemName: "network").foregroundStyle(Theme.sub)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("局域网地址").font(.caption).foregroundStyle(Theme.sub)
                                Text(state.lanServer.serverURL)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Theme.accent)
                                    .textSelection(.enabled)
                            }
                            Spacer()
                            Button {
                                state.lanServer.refreshIP()
                            } label: {
                                Image(systemName: "arrow.clockwise")
                                    .foregroundStyle(Theme.sub)
                            }
                            Button {
                                UIPasteboard.general.string = state.lanServer.serverURL
                                copied = true
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                            } label: {
                                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                                    .foregroundStyle(Theme.sub)
                            }
                        }
                        .padding(12)
                        .background(Theme.card2)
                        .clipShape(RoundedRectangle(cornerRadius: 10))

                        // 开启/关闭服务（即时状态反馈）
                        Button {
                            if state.lanServer.isRunning || state.lanServer.isStarting {
                                state.lanServer.stop()
                            } else {
                                state.lanServer.start()
                            }
                        } label: {
                            HStack {
                                if state.lanServer.isStarting {
                                    ProgressView().tint(.white)
                                } else {
                                    Image(systemName: state.lanServer.isRunning ? "stop.circle" : "play.circle.fill")
                                }
                                Text(state.lanServer.isStarting ? "开启中…"
                                     : (state.lanServer.isRunning ? "关闭服务" : "开启服务"))
                            }
                            .font(.headline).foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background((state.lanServer.isRunning ? AnyShapeStyle(Theme.red) : AnyShapeStyle(Theme.gradient())))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                        .disabled(!state.hasImportableCategory)

                        Text(state.lanServer.lastMessage.isEmpty
                             ? "开启后，同一 Wi-Fi 的设备用浏览器访问上面的地址即可上传"
                             : state.lanServer.lastMessage)
                            .font(.caption).foregroundStyle(Theme.sub)
                            .multilineTextAlignment(.center)
                    }
                    .padding(16)
                    .background(Theme.card)
                    .clipShape(RoundedRectangle(cornerRadius: 14))

                    // 实时上传进度
                    if state.lanServer.isRunning && (state.lanServer.uploadProgress > 0) {
                        VStack(spacing: 10) {
                            HStack {
                                Label("上传进度", systemImage: "arrow.up.circle")
                                    .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                                Spacer()
                                Text("\(Int(state.lanServer.uploadProgress * 100))%")
                                    .font(.subheadline.weight(.semibold)).monospacedDigit()
                                    .foregroundStyle(Theme.green)
                            }
                            ProgressView(value: state.lanServer.uploadProgress)
                                .tint(Theme.green)
                            if !state.lanServer.uploadingName.isEmpty {
                                Text(state.lanServer.uploadingName)
                                    .font(.caption).foregroundStyle(Theme.sub)
                                    .lineLimit(1)
                            }
                        }
                        .padding(16)
                        .background(Theme.card)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                    }

                    // 本地文件导入
                    VStack(spacing: 12) {
                        HStack {
                            Image(systemName: "iphone").foregroundStyle(Theme.accent)
                            Text("从本机导入").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                        }
                        Button { showFilePicker = true } label: {
                            VStack(spacing: 10) {
                                Image(systemName: "icloud.and.arrow.up")
                                    .font(.system(size: 36)).foregroundStyle(Theme.accent)
                                Text("选择音乐文件").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                                Text("支持 MP3 / M4A / WAV / FLAC，可多选")
                                    .font(.caption).foregroundStyle(Theme.sub)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 22)
                        }
                        .buttonStyle(.plain)
                        .disabled(!state.hasImportableCategory)
                        .opacity(state.hasImportableCategory ? 1 : 0.45)
                        .background(Theme.card2.opacity(0.4))
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14)
                                .stroke(Theme.accent.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [6]))
                        )
                        if state.hasImportableCategory {
                            Text("导入的音乐将归入「\(state.currentCategory?.name ?? "")」")
                                .font(.caption).foregroundStyle(Theme.green)
                        } else {
                            Text("请先选择分类，导入的音乐才有归属")
                                .font(.caption).foregroundStyle(Theme.sub)
                        }
                    }
                    .padding(16)
                    .background(Theme.card)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                }
                .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 20)
            }
        }
        .onAppear { state.lanServer.refreshIP() }
        .sheet(isPresented: $showFilePicker) {
            MusicFilePicker { urls in
                if let cid = state.currentCategoryId {
                    state.importFiles(urls, to: cid)
                } else {
                    state.toastMessage = "请先创建并进入一个分类"
                }
            }
        }
        .sheet(isPresented: $state.showCategoryPickerForImport) {
            ImportCategoryPicker()
                .environmentObject(state)
        }
    }
}

// 导入时切换分类（深色背景，避免系统 List 白色单元格）
private struct ImportCategoryPicker: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) var dismiss

    /// 只列出本地分类：WebDAV 分类无法作为上传目标
    private var localCategories: [Category] { state.categories.filter { $0.source == .local } }

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.bg.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 10) {
                        ForEach(localCategories) { cat in
                            Button {
                                state.enterCategory(cat.id)
                                dismiss()
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: cat.source == .webdav ? "server.rack" : "folder.fill")
                                        .foregroundStyle(Theme.accent)
                                    Text(cat.name).foregroundStyle(.white)
                                        .font(.subheadline.weight(.semibold))
                                    Spacer()
                                    if state.currentCategoryId == cat.id {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(Theme.green)
                                    }
                                }
                                .padding(14)
                                .background(state.currentCategoryId == cat.id
                                            ? Theme.accent.opacity(0.16) : Theme.card)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12)
                                        .stroke(state.currentCategoryId == cat.id
                                                ? Theme.accent.opacity(0.5) : .clear, lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                        if localCategories.isEmpty {
                            VStack(spacing: 10) {
                                Image(systemName: "folder.badge.plus")
                                    .font(.system(size: 36)).foregroundStyle(Theme.sub)
                                Text("还没有本地分类，请先在「音乐分类」中新建")
                                    .font(.caption).foregroundStyle(Theme.sub)
                            }
                            .frame(maxWidth: .infinity).padding(.vertical, 40)
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle("选择导入分类")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.bg, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("完成") { dismiss() }.foregroundStyle(Theme.accent)
                }
            }
        }
    }
}

// 音乐文件选择器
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
