//
//  CategoriesView.swift
//  MusicPlayer
//
//  音乐分类：本地/WebDAV 分类、进入列表、多选删除歌曲、空分类才可删除
//

import SwiftUI
import AVFoundation

struct CategoriesView: View {
    @EnvironmentObject var state: AppState
    @State private var showNewCategory = false
    @State private var editingCategory: Category? = nil
    @State private var showClearCacheConfirm = false

    private var enteredBinding: Binding<Bool> {
        Binding(
            get: { state.enteredCategoryId != nil },
            set: { if !$0 { state.enteredCategoryId = nil } }
        )
    }

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 16) {
                    // 顶部
                    HStack(spacing: 10) {
                        Text("媒体分类").font(.title2.bold()).foregroundStyle(.white)
                        Spacer()
                        // 清理缓存（垃圾桶图标）：删除 App 内视频缩略图与网络媒体缓存文件
                        Button { showClearCacheConfirm = true } label: {
                            Image(systemName: "trash.circle")
                                .font(.title2).foregroundStyle(Theme.sub)
                                .frame(width: 34, height: 34)
                                .background(Theme.card).clipShape(Circle())
                        }
                        Button { showNewCategory = true } label: {
                            Label("新建分类", systemImage: "plus")
                                .font(.caption.weight(.semibold)).foregroundStyle(.white)
                                .padding(.horizontal, 12).padding(.vertical, 8)
                                .background(Theme.gradient()).clipShape(Capsule())
                        }
                    }

                    // 全部分类
                    HStack {
                        Text("全部分类 · \(state.categories.count) 个")
                            .font(.headline).foregroundStyle(.white)
                        Spacer()
                    }

                    if state.categories.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "folder.badge.plus")
                                .font(.system(size: 40)).foregroundStyle(Theme.sub.opacity(0.6))
                            Text("还没有分类").font(.headline).foregroundStyle(.white)
                            Text("点击「新建分类」开始整理音视频")
                                .font(.caption).foregroundStyle(Theme.sub)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 40)
                    }

                    VStack(spacing: 10) {
                        ForEach(state.categories) { cat in
                            CategoryRow(
                                category: cat,
                                isCurrent: state.currentCategoryId == cat.id,
                                isLoading: state.webdavLoadingCategoryId == cat.id,
                                status: (cat.source == .webdav || cat.source == .smb) ? state.webdavMessages[cat.id] : nil,
                                onTap: { state.openCategory(cat.id) },
                                onEdit: { editingCategory = cat },
                                onReload: {
                                    if cat.source == .webdav || cat.source == .smb { state.reloadWebDAVCategory(cat.id) }
                                },
                                onDelete: {
                                    let ok = state.deleteCategory(cat.id)
                                    if ok { state.toastMessage = "分类「\(cat.name)」已删除" }
                                }
                            )
                        }
                    }

                    // 新建分类虚线入口
                    Button { showNewCategory = true } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "plus").foregroundStyle(Theme.accent)
                            Text("新建分类").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                            Text("本地 / WebDAV / SMB 资源库").font(.caption).foregroundStyle(Theme.sub)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(Theme.accent.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [5]))
                        )
                    }

                    Text("点击分类查看媒体列表（即播放队列）· 「修改」编辑分类配置 · 仅空分类可删除")
                        .font(.caption).foregroundStyle(Theme.sub.opacity(0.8))
                }
                .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 20)
            }
        }
        .sheet(isPresented: $showNewCategory) { newCategorySheet }
        .sheet(item: $editingCategory) { cat in
            NewCategorySheet(editing: cat)
                .environmentObject(state)
        }
        .sheet(isPresented: enteredBinding) {
            CategorySongsView(categoryId: state.enteredCategoryId ?? UUID())
                .environmentObject(state)
        }
        .confirmationDialog("清理缓存", isPresented: $showClearCacheConfirm, titleVisibility: .visible) {
            Button("清除缩略图与缓存文件", role: .destructive) { state.clearMediaCache() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将删除 App 内的视频缩略图与网络媒体缓存文件，不会删除本地导入的原文件。")
        }
    }

    private var newCategorySheet: some View {
        NewCategorySheet()
            .environmentObject(state)
    }
}

// MARK: - 新建 / 修改分类（选择类型 + WebDAV 配置）
private struct NewCategorySheet: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) var dismiss

    let editing: Category?

    @State private var name = ""
    @State private var type: CategorySource = .local
    @State private var host = ""
    @State private var port = "80"
    @State private var path = "/"
    @State private var username = ""
    @State private var password = ""
    @State private var useHTTPS = false
    @State private var smbHost = ""
    @State private var smbPort = "445"
    @State private var smbShare = ""
    @State private var smbPath = "/"
    @State private var smbUsername = ""
    @State private var smbPassword = ""
    @State private var testing = false
    @State private var resultMessage = ""

    init(editing: Category? = nil) {
        self.editing = editing
        if let cat = editing {
            _name = State(initialValue: cat.name)
            _type = State(initialValue: cat.source)
            if let cfg = cat.webdav {
                _host = State(initialValue: cfg.host)
                _port = State(initialValue: String(cfg.port))
                _path = State(initialValue: cfg.path)
                _username = State(initialValue: cfg.username)
                _password = State(initialValue: cfg.password)
                _useHTTPS = State(initialValue: cfg.useHTTPS)
            }
            if let cfg = cat.smb {
                _smbHost = State(initialValue: cfg.host)
                _smbPort = State(initialValue: String(cfg.port))
                _smbShare = State(initialValue: cfg.share)
                _smbPath = State(initialValue: cfg.path)
                _smbUsername = State(initialValue: cfg.username)
                _smbPassword = State(initialValue: cfg.password)
            }
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.bg.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 18) {
                        // 分类名称
                        VStack(alignment: .leading, spacing: 8) {
                            Text("分类名称").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                            TextField("例如：健身 / 客厅音乐库", text: $name)
                                .padding(14).background(Theme.card)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                                .foregroundStyle(.white)
                        }

                        // 类型选择
                        VStack(alignment: .leading, spacing: 8) {
                            Text("分类类型").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                            HStack(spacing: 10) {
                                typeButton(t: .local, title: "本地分类", icon: "folder.fill")
                                    .disabled(editing != nil)
                                typeButton(t: .webdav, title: "WebDAV", icon: "server.rack")
                                    .disabled(editing != nil)
                                typeButton(t: .smb, title: "SMB", icon: "externaldrive.connected.to.line.below")
                                    .disabled(editing != nil)
                            }
                        }

                        if type == .webdav {
                            VStack(alignment: .leading, spacing: 12) {
                                HStack {
                                    Text("WebDAV 设置").font(.headline).foregroundStyle(.white)
                                    Spacer()
                                }

                                field("主机地址", text: $host, placeholder: "192.168.1.100 或 dav.example.com")
                                    .onChange(of: host) { newValue in
                                        var cleaned = newValue
                                        if let range = cleaned.range(of: "://") {
                                            cleaned = String(cleaned[range.upperBound...])
                                        }
                                        cleaned = cleaned.replacingOccurrences(of: "/", with: "")
                                        if cleaned != newValue { host = cleaned }
                                    }
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text("端口").font(.caption).foregroundStyle(Theme.sub)
                                        TextField("80", text: $port)
                                            .keyboardType(.numberPad)
                                            .padding(12).background(Theme.card)
                                            .clipShape(RoundedRectangle(cornerRadius: 10))
                                            .foregroundStyle(.white)
                                    }
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text("路径").font(.caption).foregroundStyle(Theme.sub)
                                        TextField("/", text: $path)
                                            .padding(12).background(Theme.card)
                                            .clipShape(RoundedRectangle(cornerRadius: 10))
                                            .foregroundStyle(.white)
                                    }
                                }
                                field("登录用户名", text: $username, placeholder: "用户名（可留空）")
                                secureField("登录密码", text: $password, placeholder: "密码（可留空）")

                                Toggle("使用 HTTPS", isOn: $useHTTPS)
                                    .foregroundStyle(.white)
                                    .padding(12).background(Theme.card)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))

                                Text("将连接到 \(previewURL)")
                                    .font(.caption).foregroundStyle(Theme.accent)
                                    .lineLimit(1)
                            }
                            .padding(14)
                            .background(Theme.card2.opacity(0.5))
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                        }

                        if type == .smb {
                            VStack(alignment: .leading, spacing: 12) {
                                HStack {
                                    Text("SMB 设置").font(.headline).foregroundStyle(.white)
                                    Spacer()
                                }
                                field("主机地址", text: $smbHost, placeholder: "192.168.1.100 或 NAS 名称")
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text("端口").font(.caption).foregroundStyle(Theme.sub)
                                        TextField("445", text: $smbPort)
                                            .keyboardType(.numberPad)
                                            .padding(12).background(Theme.card)
                                            .clipShape(RoundedRectangle(cornerRadius: 10))
                                            .foregroundStyle(.white)
                                    }
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text("共享名").font(.caption).foregroundStyle(Theme.sub)
                                        TextField("media", text: $smbShare)
                                            .padding(12).background(Theme.card)
                                            .clipShape(RoundedRectangle(cornerRadius: 10))
                                            .foregroundStyle(.white)
                                    }
                                }
                                field("目录路径", text: $smbPath, placeholder: "/电影（可留空为共享根目录）")
                                field("用户名", text: $smbUsername, placeholder: "用户名（可留空）")
                                secureField("密码", text: $smbPassword, placeholder: "密码（可留空）")
                                Text("将连接到 \(smbPreview)")
                                    .font(.caption).foregroundStyle(Theme.accent)
                                    .lineLimit(1)
                            }
                            .padding(14)
                            .background(Theme.card2.opacity(0.5))
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                        }

                        // 连接状态 / 结果提示（紧跟按钮上方，立即可见）
                        if testing || !resultMessage.isEmpty {
                            HStack(spacing: 8) {
                                if testing {
                                    ProgressView().tint(Theme.accent)
                                    Text("正在连接 \(type == .smb ? smbPreview : previewURL) …")
                                        .font(.caption).foregroundStyle(Theme.accent)
                                } else {
                                    Image(systemName: resultMessage.hasPrefix("成功") ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                        .foregroundStyle(resultMessage.hasPrefix("成功") ? Theme.green : Theme.red)
                                    Text(resultMessage).font(.caption).foregroundStyle(.white)
                                }
                            }
                            .padding(12).background(Theme.card)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        }

                        // 创建按钮
                        Button {
                            createCategory()
                        } label: {
                            HStack {
                                if testing { ProgressView().tint(.white) }
                                Text(testing ? "连接中…" : buttonTitle)
                                    .font(.headline)
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity).padding(.vertical, 14)
                            .background(Theme.gradient()).clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || testing)
                    }
                    .padding(20)
                }
            }
            .navigationTitle(editing != nil ? "修改分类" : "新建分类")
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }.foregroundStyle(Theme.sub)
                }
            }
        }
    }

    private var buttonTitle: String {
        let isRemote = type == .webdav || type == .smb
        if editing != nil {
            return isRemote ? "连接并保存修改" : "保存修改"
        }
        return isRemote ? "连接并创建分类库" : "创建分类"
    }

    private var previewURL: String {
        let scheme = useHTTPS ? "https" : "http"
        var p = path.isEmpty ? "/" : path
        if !p.hasPrefix("/") { p = "/" + p }
        return "\(scheme)://\(host.isEmpty ? "主机" : host):\(port)\(p)"
    }

    private var smbPreview: String {
        "\\\\\(smbHost.isEmpty ? "主机" : smbHost)\\\(smbShare.isEmpty ? "共享名" : smbShare)\(smbPath)"
    }

    private func typeButton(t: CategorySource, title: String, icon: String) -> some View {
        Button {
            type = t
            resultMessage = ""
        } label: {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.title3)
                Text(title).font(.caption.weight(.semibold))
            }
            .foregroundStyle(type == t ? .white : Theme.sub)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(type == t ? AnyShapeStyle(Theme.gradient()) : AnyShapeStyle(Theme.card))
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }

    private func field(_ label: String, text: Binding<String>, placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.caption).foregroundStyle(Theme.sub)
            TextField(placeholder, text: text)
                .padding(12).background(Theme.card)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .foregroundStyle(.white)
        }
    }

    private func secureField(_ label: String, text: Binding<String>, placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.caption).foregroundStyle(Theme.sub)
            SecureField(placeholder, text: text)
                .padding(12).background(Theme.card)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .foregroundStyle(.white)
        }
    }

    private func createCategory() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let editing = editing {
            // 修改已有分类
            if type == .local {
                state.updateCategory(id: editing.id, name: trimmed)
                dismiss()
            } else if type == .smb {
                guard let config = makeSMBConfig() else { return }
                testing = true
                resultMessage = ""
                state.updateSMBCategory(id: editing.id, name: trimmed, config: config) { ok, msg in
                    DispatchQueue.main.async {
                        testing = false
                        resultMessage = (ok ? "成功：" : "") + msg
                        if ok { DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { dismiss() } }
                    }
                }
            } else {
                guard let config = makeConfig() else { return }
                testing = true
                resultMessage = ""
                state.updateWebDAVCategory(id: editing.id, name: trimmed, config: config) { ok, msg in
                    DispatchQueue.main.async {
                        testing = false
                        resultMessage = (ok ? "成功：" : "") + msg
                        if ok { DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { dismiss() } }
                    }
                }
            }
        } else if type == .local {
            state.addCategory(name: trimmed)
            dismiss()
        } else if type == .smb {
            guard let config = makeSMBConfig() else { return }
            testing = true
            resultMessage = ""
            state.addSMBCategory(name: trimmed, config: config) { ok, _, msg in
                DispatchQueue.main.async {
                    testing = false
                    resultMessage = (ok ? "成功：" : "") + msg
                    if ok { DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { dismiss() } }
                }
            }
        } else {
            guard let config = makeConfig() else { return }
            testing = true
            resultMessage = ""
            state.addWebDAVCategory(name: trimmed, config: config) { ok, _, msg in
                DispatchQueue.main.async {
                    testing = false
                    resultMessage = (ok ? "成功：" : "") + msg
                    if ok { DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { dismiss() } }
                }
            }
        }
    }

    private func makeConfig() -> WebDAVConfig? {
        let h = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !h.isEmpty else {
            resultMessage = "请填写主机地址"
            return nil
        }
        return WebDAVConfig(host: h,
                            port: Int(port.trimmingCharacters(in: .whitespaces)) ?? 80,
                            path: path.trimmingCharacters(in: .whitespaces),
                            username: username,
                            password: password,
                            useHTTPS: useHTTPS)
    }

    private func makeSMBConfig() -> SMBConfig? {
        let h = smbHost.trimmingCharacters(in: .whitespacesAndNewlines)
        let share = smbShare.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !h.isEmpty else {
            resultMessage = "请填写主机地址"
            return nil
        }
        guard !share.isEmpty else {
            resultMessage = "请填写共享名"
            return nil
        }
        return SMBConfig(host: h,
                         port: Int(smbPort.trimmingCharacters(in: .whitespaces)) ?? 445,
                         share: share,
                         path: smbPath.trimmingCharacters(in: .whitespaces),
                         username: smbUsername,
                         password: smbPassword)
    }
}

// MARK: - 分类音乐列表：多选删除 / WebDAV 重新加载
struct CategorySongsView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) var dismiss
    let categoryId: UUID
    @State private var selected: Set<UUID> = []
    @State private var editing = false
    // 视图偏好（列表/网格、排序方式）——用户可在「...」设置弹窗里切换
    @AppStorage("mediaViewMode") private var viewMode: Int = 0        // 0=列表 1=网格
    @AppStorage("mediaSortMode") private var sortMode: Int = 0        // 0=名称 1=日期(新→旧)
    @State private var showSettings = false

    private var category: Category? { state.categories.first { $0.id == categoryId } }
    private var songs: [Song] { category?.songs ?? [] }
    private var isRemote: Bool { category?.source == .webdav || category?.source == .smb }
    private var isLoading: Bool { state.webdavLoadingCategoryId == categoryId }
    private var inSubfolder: Bool { !(state.webdavPathStacks[categoryId]?.isEmpty ?? true) }
    private var folders: [WebDAVItem] {
        isRemote ? (state.webdavFolderItems[categoryId]?.filter { $0.isDirectory } ?? []) : []
    }

    /// 排序后的文件夹（网络分类）：文件夹始终置顶，按名称或日期排序
    private var sortedFolders: [WebDAVItem] {
        folders.sorted { a, b in
            if sortMode == 1, let da = a.modifiedDate, let db = b.modifiedDate {
                return da > db
            }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    /// 排序后的文件列表
    private var sortedSongs: [Song] {
        songs.sorted { a, b in
            if sortMode == 1 {
                if let da = a.fileDate, let db = b.fileDate { return da > db }
                if a.fileDate != nil { return true }
                if b.fileDate != nil { return false }
            }
            return a.title.localizedStandardCompare(b.title) == .orderedAscending
        }
    }

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    // 返回上一级（网络子目录时）—— 始终可视化，不再依赖手势
                    if isRemote && inSubfolder {
                        Button { state.goUpWebDAVFolder(categoryId) } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "chevron.left")
                                    .font(.title3.weight(.semibold)).foregroundStyle(.white)
                                Text("上一级").font(.caption).foregroundStyle(.white)
                            }
                            .frame(minWidth: 44, minHeight: 44)
                            .background(Theme.card).clipShape(Capsule())
                        }
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(category?.name ?? "分类").font(.title3.bold()).foregroundStyle(.white)
                        Text(isRemote ? "\(songs.count) 个文件 · \(state.webdavPathText(categoryId))"
                                      : "\(songs.count) 首歌曲")
                            .font(.caption).foregroundStyle(Theme.sub)
                            .lineLimit(1)
                    }
                    Spacer()
                    // 本地分类保留选择（多选删除）
                    if !isRemote {
                        Button { editing.toggle(); selected.removeAll() } label: {
                            Text(editing ? "完成" : "选择")
                                .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
                        }
                    }
                    // 「...」显示设置（列表/网格、排序）——本地与网络分类一致
                    Button { showSettings = true } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.title3).foregroundStyle(Theme.accent)
                            .frame(width: 40, height: 40)
                            .background(Theme.card).clipShape(Circle())
                    }
                    // 明确的关闭按钮：任何时候都能返回「媒体分类」主页
                    Button { closeSheet() } label: {
                        Image(systemName: "xmark")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                            .background(Theme.card).clipShape(Circle())
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 12)

                if isLoading {
                    VStack(spacing: 10) {
                        ProgressView().tint(Theme.accent)
                        Text("正在加载网络目录…").font(.caption).foregroundStyle(Theme.sub)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 20)
                } else if isRemote, !state.webdavError.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.red)
                        Text(state.webdavError).font(.caption).foregroundStyle(.white)
                        Spacer()
                        Button("重试") { state.reloadWebDAVCategory(categoryId) }
                            .font(.caption.weight(.semibold)).foregroundStyle(Theme.accent)
                    }
                    .padding(12)
                    .background(Theme.red.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .padding(.horizontal, 20)
                }

                ScrollView {
                    if songs.isEmpty && folders.isEmpty && !isLoading {
                        VStack(spacing: 10) {
                            Image(systemName: "music.note.list")
                                .font(.system(size: 40)).foregroundStyle(Theme.sub.opacity(0.6))
                            Text(isRemote ? "目录中没有文件" : "该分类还没有媒体文件")
                                .font(.subheadline).foregroundStyle(Theme.sub)
                            if isRemote, let msg = state.webdavMessages[categoryId], !msg.isEmpty {
                                Text(msg).font(.caption).foregroundStyle(Theme.sub)
                                    .multilineTextAlignment(.center)
                            }
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 50)
                    } else if viewMode == 1 {
                        // 网格视图：2 列，视频自动生成缩略图
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 12) {
                            ForEach(sortedFolders) { item in folderGridCell(item) }
                            ForEach(sortedSongs) { song in songGridCell(song) }
                        }
                        .padding(.horizontal, 20)
                    } else {
                        // 列表视图（现状）
                        LazyVStack(spacing: 10) {
                            ForEach(sortedFolders) { item in folderListRow(item) }
                            ForEach(sortedSongs) { song in songListRow(song) }
                        }
                        .padding(.horizontal, 20)
                    }
                }

                if editing {
                    HStack(spacing: 12) {
                        Button { selected = Set(songs.map { $0.id }) } label: {
                            Text("全选").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
                        }
                        Spacer()
                        Button {
                            state.deleteSongs(selected, in: categoryId)
                            selected.removeAll()
                            editing = false
                        } label: {
                            Label("删除所选 \(selected.count) 项", systemImage: "trash")
                                .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                                .padding(.horizontal, 16).padding(.vertical, 10)
                                .background(selected.isEmpty ? Theme.sub.opacity(0.4) : Theme.red)
                                .clipShape(Capsule())
                        }
                        .disabled(selected.isEmpty)
                    }
                    .padding(16)
                    .background(Theme.card2)
                }
            }
        }
        .onAppear {
            if isRemote { state.reloadWebDAVCategory(categoryId) }
        }
        // 切换目录：中断上一目录在途生成任务；新目录可见 cell 的 onAppear 会按需重新请求
        .onChange(of: thumbnailBatchKey) { _ in
            ThumbnailStore.shared.cancelCurrentDirectory()
        }
        .sheet(isPresented: $showSettings) { settingsSheet }
    }

    /// 目录标识（本地/网络路径 + 排序），用于感知切换目录并中止旧任务
    private var thumbnailBatchKey: String {
        let path = isRemote ? state.webdavPathText(categoryId) : "local"
        return "\(path)|\(sortMode)"
    }

    // MARK: - 列表显示设置弹窗（深色卡片，避免系统 List 在浅色模式白底白字）
    private var settingsSheet: some View {
        NavigationStack {
            ZStack {
                Theme.bg.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("显示方式").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.sub)
                            settingOption(icon: "list.bullet", title: "列表", selected: viewMode == 0) { viewMode = 0 }
                            settingOption(icon: "square.grid.2x2", title: "网格（2 列）", selected: viewMode == 1) { viewMode = 1 }
                        }
                        VStack(alignment: .leading, spacing: 10) {
                            Text("排列").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.sub)
                            settingOption(icon: "textformat.abc", title: "名称", selected: sortMode == 0) { sortMode = 0 }
                            settingOption(icon: "arrow.down", title: "日期（最新在前）", selected: sortMode == 1) { sortMode = 1 }
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle("显示设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.bg, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { showSettings = false }.foregroundStyle(Theme.accent)
                }
            }
        }
        .presentationDetents([.medium])
        .environment(\.colorScheme, .dark)
    }

    /// 深色背景 + 浅色字的设置项，与弹出菜单风格一致
    private func settingOption(icon: String, title: String, selected: Bool,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon).foregroundStyle(Theme.accent).frame(width: 24)
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                Spacer()
                if selected {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent)
                }
            }
            .padding(14)
            .background(selected ? Theme.accent.opacity(0.16) : Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(selected ? Theme.accent.opacity(0.5) : .clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - 列表行
    private func folderListRow(_ item: WebDAVItem) -> some View {
        Button { state.enterWebDAVFolder(categoryId, item: item) } label: {
            HStack(spacing: 12) {
                Image(systemName: "folder.fill")
                    .font(.title3).foregroundStyle(Theme.accent)
                    .frame(width: 34, height: 34)
                    .background(Theme.accent.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 9))
                Text(item.name).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(Theme.sub)
            }
            .padding(12)
            .background(Theme.card2)
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }

    private func songListRow(_ song: Song) -> some View {
        let isCurrent = state.currentSong?.id == song.id
        return HStack(spacing: 12) {
            if editing {
                Image(systemName: selected.contains(song.id) ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected.contains(song.id) ? Theme.accent : Theme.sub)
                    .onTapGesture { toggleSelect(song.id) }
            }
            if song.isVideo {
                VideoThumbnail(song: song)
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 9))
            } else {
                AlbumArt(title: song.title, image: state.artwork(for: song), size: 44)
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(song.title).font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                    if song.isVideo {
                        Text("视频").font(.caption2.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Theme.accent.opacity(0.14)).clipShape(Capsule())
                    }
                }
                Text(song.artist).font(.caption).foregroundStyle(Theme.sub)
            }
            Spacer()
            if isCurrent {
                HStack(spacing: 3) {
                    Image(systemName: "waveform").font(.caption2).foregroundStyle(Theme.green)
                    Text("正在播放").font(.caption2).foregroundStyle(Theme.green)
                }
            }
            if song.remoteURL != nil {
                Image(systemName: "cloud").font(.caption).foregroundStyle(Theme.accent)
            }
            Text(song.durationText).font(.caption.monospacedDigit()).foregroundStyle(Theme.sub)
        }
        .padding(12)
        .background(isCurrent ? Theme.accent.opacity(0.16) : Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(isCurrent ? Theme.accent.opacity(0.5) : .clear, lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            if editing { toggleSelect(song.id) }
            else { state.playFromList(song, categoryId: categoryId, queue: sortedSongs) }
        }
    }

    // MARK: - 网格单元（文件夹 / 音频 / 视频统一骨架：固定尺寸 + 背景层 + 圆角 + 文件名两行居中）
    /// 统一的图片区容器：显式像素尺寸，杜绝 aspectRatio 在滚动视图里被图片固有尺寸撑歪
    private func gridMediaArea<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ZStack {
            Rectangle().fill(Theme.card2)   // 卡片背景层保留（文件夹/无封面时可见）
            content()
        }
        .frame(width: GridMetrics.cardWidth, height: GridMetrics.imageHeight)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .clipped()
    }

    /// 统一文件名区：固定宽度、两行居中，避免长短名称导致列宽不齐
    private func gridCaption(_ name: String, isCurrent: Bool = false) -> some View {
        VStack(spacing: 2) {
            Text(name)
                .font(.caption.weight(.semibold)).foregroundStyle(.white)
                .lineLimit(2).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if isCurrent {
                Text("正在播放").font(.caption2).foregroundStyle(Theme.green)
            }
        }
        // 固定高度：1 行 / 2 行文件名不会造成卡片高低差，同一行所有卡片整齐对齐
        .frame(width: GridMetrics.cardWidth, height: 36, alignment: .top)
    }

    private func folderGridCell(_ item: WebDAVItem) -> some View {
        Button { state.enterWebDAVFolder(categoryId, item: item) } label: {
            VStack(spacing: 8) {
                gridMediaArea {
                    Image(systemName: "folder.fill")
                        .font(.system(size: 44))
                        .foregroundStyle(Theme.accent.opacity(0.85))
                }
                gridCaption(item.name)
            }
        }
        .buttonStyle(.plain)
    }

    private func songGridCell(_ song: Song) -> some View {
        let isCurrent = state.currentSong?.id == song.id
        return VStack(spacing: 8) {
            gridMediaArea {
                ZStack(alignment: .bottomTrailing) {
                    if song.isVideo {
                        VideoThumbnail(song: song)
                    } else if let img = state.artwork(for: song) {
                        Image(uiImage: img).resizable().scaledToFill()
                            .frame(width: GridMetrics.cardWidth, height: GridMetrics.imageHeight).clipped()
                    } else {
                        Image(systemName: "music.note").font(.system(size: 34)).foregroundStyle(Theme.sub)
                    }
                    if song.isVideo {
                        Image(systemName: "play.circle.fill").font(.title2).foregroundStyle(.white)
                            .shadow(radius: 3).padding(8)
                    }
                }
            }
            gridCaption(song.title, isCurrent: isCurrent)
        }
        .contentShape(Rectangle())
        .onTapGesture { state.playFromList(song, categoryId: categoryId, queue: sortedSongs) }
    }

    /// 关闭媒体列表，返回「媒体分类」主页；同时清空网络导航栈，下次进入从根目录开始
    private func closeSheet() {
        state.closeCategory(categoryId)
        withAnimation { state.enteredCategoryId = nil }
    }

    private func toggleSelect(_ id: UUID) {
        if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
    }
}

// MARK: - 网格卡片统一尺寸（本地音频 / 网络视频 / 文件夹三者完全一致，锁定列宽与图片高度）
private enum GridMetrics {
    static let horizontalPadding: CGFloat = 20
    static let spacing: CGFloat = 10
    /// 2 列等宽卡片：屏宽 - 左右内边距 - 列间距，再除以 2
    static var cardWidth: CGFloat {
        (UIScreen.main.bounds.width - horizontalPadding * 2 - spacing) / 2
    }
    /// 图片区固定 16:9 高度（显式像素，避免 aspectRatio 在滚动视图中被图片固有尺寸撑歪）
    static var imageHeight: CGFloat { cardWidth * 9 / 16 }
}

// MARK: - 视频缩略图：可视区按需生成 + 内存缓存 + 细粒度刷新（同类 APP 的快速方案）
final class ThumbnailStore {
    static let shared = ThumbnailStore()

    /// 内存缓存（主线程只读，零磁盘 IO；body 里用它）
    private var memory: [String: UIImage] = [:]
    /// key -> 批次令牌；切换目录时递增令牌作废旧任务
    private var inFlight: [String: Int] = [:]
    /// per-key 回调：生成完成只刷新对应的 cell，不做全局刷新
    private var listeners: [String: [(UIImage?) -> Void]] = [:]
    private var session: Int = 0
    private let lock = NSLock()
    /// 10 路并发（配合按需生成，同时最多只有屏幕可见的十余张）
    private let queue = DispatchQueue(label: "thumb.gen", qos: .userInitiated, attributes: .concurrent)
    private let concurrency = DispatchSemaphore(value: 10)

    /// 统一缓存 key：以文件名为准（不含路径），同名复用、改名失效重生成
    static func cacheKey(for song: Song) -> String {
        let name: String
        if let f = song.fileName { name = (f as NSString).lastPathComponent }
        else if let r = song.remoteURL { name = (r as NSString).lastPathComponent }
        else { name = song.title }
        return name.utf8.map { String(format: "%02x", $0) }.joined()
    }

    /// 卡片缩略图像素尺寸（16:9，@2x 约 320×180，够清晰且解码快）
    private static let thumbPixelSize = CGSize(width: 320, height: 180)

    /// 缩略图磁盘缓存目录（App 缓存目录，下次进入相同文件夹直接命中）
    static let thumbnailDir: URL = {
        let d = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("video_thumbnails", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    private func fileURL(for key: String) -> URL {
        Self.thumbnailDir.appendingPathComponent(key + ".jpg")
    }

    /// 只查内存缓存（微秒级、无磁盘 IO，可在 body 主线程安全调用）
    func memoryImage(for key: String) -> UIImage? {
        lock.lock(); defer { lock.unlock() }
        return memory[key]
    }

    /// 切换/离开目录：递增令牌作废旧任务并通知等待者，切回后可见 cell 会重新请求（按需重建）
    func cancelCurrentDirectory() {
        lock.lock()
        session += 1
        inFlight.removeAll()
        let pending = listeners
        listeners.removeAll()
        lock.unlock()
        DispatchQueue.main.async { pending.values.flatMap { $0 }.forEach { $0(nil) } }
    }

    /// 请求缩略图（可视区 cell 的 onAppear 调用）
    /// - 内存命中：同步回调，立即显示
    /// - 否则后台读磁盘缓存 / 生成首帧，完成后只回调该 cell
    @discardableResult
    func request(key: String,
                 source: (url: URL, headers: [String: String])?,
                 completion: @escaping (UIImage?) -> Void) -> UIImage? {
        lock.lock()
        if let img = memory[key] {
            lock.unlock()
            completion(img)
            return img
        }
        if inFlight[key] != nil {              // 已在生成：只登记监听，不重复起任务
            listeners[key, default: []].append(completion)
            lock.unlock()
            return nil
        }
        let token = session
        inFlight[key] = token
        listeners[key] = [completion]
        lock.unlock()

        queue.async {
            self.concurrency.wait()
            defer { self.concurrency.signal() }

            // 批次校验：切目录后旧任务直接丢弃
            self.lock.lock()
            let valid = (self.inFlight[key] == token && token == self.session)
            self.lock.unlock()
            guard valid else {
                self.finish(key: key, token: token, image: nil)
                return
            }

            var result: UIImage?
            // 1) 磁盘缓存：后台读，绝不阻塞主线程
            if let data = try? Data(contentsOf: self.fileURL(for: key)),
               let img = UIImage(data: data) {
                result = img
            } else if let source = source {
                // 2) 生成首帧
                result = self.makeThumbnail(source: source)
                if let result = result, let data = result.jpegData(compressionQuality: 0.8) {
                    try? data.write(to: self.fileURL(for: key))
                }
            }
            self.finish(key: key, token: token, image: result)
        }
        return nil
    }

    /// 生成完成：主线程写入内存 + 只回调该 key 的监听者（细粒度刷新）
    private func finish(key: String, token: Int, image: UIImage?) {
        DispatchQueue.main.async {
            self.lock.lock()
            if self.inFlight[key] == token { self.inFlight[key] = nil }
            let callbacks = self.listeners.removeValue(forKey: key) ?? []
            if let image = image, token == self.session { self.memory[key] = image }
            self.lock.unlock()
            callbacks.forEach { $0(image) }
        }
    }

    /// 取首帧：本地文件直接生成；网络文件先 Range 预取头部（含 moov + 首帧关键帧），
    /// 从本地临时文件取帧，避免 AVFoundation 对 HTTP 反复 range 探测导致的数秒延迟。
    private func makeThumbnail(source: (url: URL, headers: [String: String])) -> UIImage? {
        if source.url.isFileURL {
            return firstFrame(from: source.url, headers: [:])
        }
        // WebDAV：只下载文件头部 3MB（首帧关键帧通常在此），失败则回退原 URL
        var request = URLRequest(url: source.url)
        request.setValue("bytes=0-3145727", forHTTPHeaderField: "Range")
        for (k, v) in source.headers { request.setValue(v, forHTTPHeaderField: k) }
        let sem = DispatchSemaphore(value: 0)
        var head: Data?
        URLSession.shared.dataTask(with: request) { data, resp, _ in
            if let http = resp as? HTTPURLResponse, http.statusCode == 206, let data = data {
                head = data
            }
            sem.signal()
        }.resume()
        _ = sem.wait(timeout: .now() + 4)
        if let data = head, !data.isEmpty {
            let tmp = Self.thumbnailDir.appendingPathComponent("head_\(UUID().uuidString).mp4")
            if (try? data.write(to: tmp)) != nil {
                let img = firstFrame(from: tmp, headers: [:])
                try? FileManager.default.removeItem(at: tmp)
                if let img = img { return img }
            }
        }
        // 回退：服务器不支持 Range 时走原路径
        return firstFrame(from: source.url, headers: source.headers)
    }

    /// 从给定 URL 取首帧（0s / 0.5s，文件头关键帧，最快）
    private func firstFrame(from url: URL, headers: [String: String]) -> UIImage? {
        let options: [String: Any] = headers.isEmpty ? [:] : ["AVURLAssetHTTPHeaderFieldsKey": headers]
        let asset = AVURLAsset(url: url, options: options)
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = Self.thumbPixelSize
        gen.requestedTimeToleranceBefore = CMTime.indefinite   // 允许用最近关键帧，最快
        gen.requestedTimeToleranceAfter = CMTime.indefinite
        for t in [CMTime(seconds: 0.5, preferredTimescale: 600), CMTime.zero] {
            if let cg = try? gen.copyCGImage(at: t, actualTime: nil) {
                return UIImage(cgImage: cg)
            }
        }
        return nil
    }

    /// 清空全部缩略图（内存 + 磁盘）
    func clearAll() {
        lock.lock()
        session += 1
        memory.removeAll()
        inFlight.removeAll()
        let pending = listeners
        listeners.removeAll()
        lock.unlock()
        DispatchQueue.main.async { pending.values.flatMap { $0 }.forEach { $0(nil) } }
        if let files = try? FileManager.default.contentsOfDirectory(at: Self.thumbnailDir, includingPropertiesForKeys: nil) {
            for f in files { try? FileManager.default.removeItem(at: f) }
        }
    }
}

// MARK: - 视频缩略图（可视区懒加载：body 只查内存零磁盘 IO，生成完成只刷新本 cell）
private struct VideoThumbnail: View {
    @EnvironmentObject var state: AppState
    let song: Song
    /// 每个 cell 独立状态：生成完成只更新自己，不触发全列表刷新（滑动不卡的关键）
    @State private var image: UIImage?

    private var cacheKey: String { ThumbnailStore.cacheKey(for: song) }

    var body: some View {
        ZStack {
            if let img = image ?? ThumbnailStore.shared.memoryImage(for: cacheKey) {
                Image(uiImage: img)
                    .resizable().scaledToFill()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
            } else {
                // 生成中/无源：纯色占位，无边框
                Rectangle().fill(Theme.card2)
                Image(systemName: "video.fill").font(.title2).foregroundStyle(Theme.accent.opacity(0.6))
            }
        }
        // 尺寸完全交给父容器（网格 gridMediaArea / 列表 44×44），保证本地与网络、列表与网格一致
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { request() }
        // cell 复用：song 变化（key 不同）时清空旧图并重新请求，避免错位显示
        .onChange(of: cacheKey) { _ in
            image = nil
            request()
        }
    }

    /// 可见时才请求（LazyVGrid 只对进入屏幕的 cell 调 onAppear）→ 同类 APP 的实时按需生成
    private func request() {
        let source = state.thumbnailSource(for: song)
        ThumbnailStore.shared.request(key: cacheKey, source: source) { img in
            self.image = img
        }
    }
}

private struct CategoryRow: View {
    let category: Category
    let isCurrent: Bool
    let isLoading: Bool
    let status: String?
    let onTap: () -> Void
    let onEdit: () -> Void
    let onReload: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            // 点击名称进入
            Button(action: onTap) {
                HStack(spacing: 12) {
                    Image(systemName: category.source == .webdav ? "server.rack" : category.source == .smb ? "externaldrive.connected.to.line.below" : "folder.fill")
                        .font(.title3).foregroundStyle(isCurrent ? Theme.accent : Theme.sub)
                        .frame(width: 34, height: 34)
                        .background(isCurrent ? Theme.accent.opacity(0.15) : Theme.card2)
                        .clipShape(RoundedRectangle(cornerRadius: 9))
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(category.name).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                            if category.source == .webdav || category.source == .smb {
                                Text(category.source == .smb ? "SMB" : "WebDAV")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(Theme.accent)
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(Theme.accent.opacity(0.12)).clipShape(Capsule())
                            }
                        }
                        Text("\(category.songs.count) 个媒体 · 点击查看列表")
                            .font(.caption).foregroundStyle(Theme.sub)
                        if let status = status, !status.isEmpty {
                            Text(status)
                                .font(.caption2)
                                .foregroundStyle(status.hasPrefix("连接成功") ? Theme.green
                                                 : status.contains("失败") ? Theme.red : Theme.accent)
                                .lineLimit(2)
                        }
                    }
                    Spacer()
                    if isLoading {
                        ProgressView().tint(Theme.accent).scaleEffect(0.8)
                    } else if isCurrent {
                        Text("已进入").font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.green)
                            .padding(.horizontal, 9).padding(.vertical, 4)
                            .background(Theme.green.opacity(0.12)).clipShape(Capsule())
                    }
                }
            }
            .buttonStyle(.plain)
            // 网络分类重新加载
            if category.source == .webdav || category.source == .smb {
                Button(action: onReload) {
                    Image(systemName: "arrow.clockwise")
                        .font(.subheadline).foregroundStyle(Theme.accent)
                        .frame(width: 32, height: 32)
                        .background(Theme.accent.opacity(0.1)).clipShape(Circle())
                }
            }
            // 修改分类（名称 / WebDAV 配置）
            Button(action: onEdit) {
                Image(systemName: "square.and.pencil")
                    .font(.subheadline).foregroundStyle(Theme.accent)
                    .frame(width: 32, height: 32)
                    .background(Theme.accent.opacity(0.1)).clipShape(Circle())
            }
            // 删除（本地分类需为空才可删；网络分类可直接删）
            Button(action: onDelete) {
                Image(systemName: "trash")
                    .font(.subheadline)
                    .foregroundStyle(category.source == .local && !category.songs.isEmpty ? Theme.sub.opacity(0.5) : Theme.red)
                    .frame(width: 32, height: 32)
                    .background(Color.red.opacity(0.1)).clipShape(Circle())
            }
        }
        .padding(12)
        .background(isCurrent ? Theme.accent.opacity(0.12) : Theme.card)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(isCurrent ? Theme.accent.opacity(0.5) : .clear, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}
