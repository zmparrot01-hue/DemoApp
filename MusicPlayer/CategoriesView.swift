//
//  CategoriesView.swift
//  MusicPlayer
//
//  音乐分类：进入分类列表、多选删除歌曲、空分类才可删除
//

import SwiftUI

struct CategoriesView: View {
    @EnvironmentObject var state: AppState
    @State private var showNewCategory = false
    @State private var newName = ""
    @State private var enteredCategoryId: UUID? = nil

    private var enteredBinding: Binding<Bool> {
        Binding(
            get: { enteredCategoryId != nil },
            set: { if !$0 { enteredCategoryId = nil } }
        )
    }

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 16) {
                    // 顶部
                    HStack {
                        Text("音乐分类").font(.title2.bold()).foregroundStyle(.white)
                        Spacer()
                        Button { showNewCategory = true } label: {
                            Label("新建分类", systemImage: "plus")
                                .font(.caption.weight(.semibold)).foregroundStyle(.white)
                                .padding(.horizontal, 12).padding(.vertical, 8)
                                .background(Theme.gradient()).clipShape(Capsule())
                        }
                    }

                    // 当前已进入横幅
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(state.hasEnteredCategory ? Theme.green : Theme.sub)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("当前已进入").font(.caption).foregroundStyle(Theme.sub)
                            Text(state.currentCategory?.name ?? "未进入分类")
                                .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                        }
                        Spacer()
                        if state.hasEnteredCategory {
                            Button("退出") { state.exitCategory() }
                                .font(.caption.weight(.semibold)).foregroundStyle(Theme.sub)
                        }
                    }
                    .padding(14)
                    .background((state.hasEnteredCategory ? Theme.green : Theme.card).opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 14))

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
                            Text("点击「新建分类」开始整理音乐")
                                .font(.caption).foregroundStyle(Theme.sub)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 40)
                    }

                    VStack(spacing: 10) {
                        ForEach(state.categories) { cat in
                            CategoryRow(
                                category: cat,
                                isCurrent: state.currentCategoryId == cat.id,
                                onTap: { enteredCategoryId = cat.id },
                                onEnter: { state.enterCategory(cat.id) },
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
                            Text("用于存放之后上传的音乐").font(.caption).foregroundStyle(Theme.sub)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(Theme.accent.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [5]))
                        )
                    }

                    Text("点击分类名称进入音乐列表 · 仅空分类可删除")
                        .font(.caption).foregroundStyle(Theme.sub.opacity(0.8))
                }
                .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 20)
            }
        }
        .sheet(isPresented: $showNewCategory) { newCategorySheet }
        .sheet(isPresented: enteredBinding) {
            CategorySongsView(categoryId: enteredCategoryId ?? UUID())
                .environmentObject(state)
        }
    }

    private var newCategorySheet: some View {
        NavigationStack {
            ZStack {
                Theme.bg.ignoresSafeArea()
                VStack(spacing: 20) {
                    TextField("分类名称，例如：健身", text: $newName)
                        .padding(14)
                        .background(Theme.card)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .foregroundStyle(.white)
                    Button {
                        state.addCategory(name: newName)
                        newName = ""
                        showNewCategory = false
                    } label: {
                        Text("创建分类").font(.headline).foregroundStyle(.white)
                            .frame(maxWidth: .infinity).padding(.vertical, 14)
                            .background(Theme.gradient()).clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    Spacer()
                }
                .padding(20)
                .navigationTitle("新建分类")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { showNewCategory = false }.foregroundStyle(Theme.sub)
                    }
                }
            }
        }
    }
}

// 分类音乐列表：多选删除
struct CategorySongsView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) var dismiss
    let categoryId: UUID
    @State private var selected: Set<UUID> = []
    @State private var editing = false

    private var category: Category? { state.categories.first { $0.id == categoryId } }
    private var songs: [Song] { category?.songs ?? [] }

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.left")
                            .font(.title3.weight(.semibold)).foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .background(Theme.card).clipShape(Circle())
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(category?.name ?? "分类").font(.title3.bold()).foregroundStyle(.white)
                        Text("\(songs.count) 首歌曲").font(.caption).foregroundStyle(Theme.sub)
                    }
                    Spacer()
                    Button { editing.toggle(); selected.removeAll() } label: {
                        Text(editing ? "完成" : "选择")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
                    }
                }
                .padding(.horizontal, 20).padding(.vertical, 12)

                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(songs) { song in
                            HStack(spacing: 12) {
                                if editing {
                                    Image(systemName: selected.contains(song.id) ? "checkmark.circle.fill" : "circle")
                                        .font(.title3)
                                        .foregroundStyle(selected.contains(song.id) ? Theme.accent : Theme.sub)
                                        .onTapGesture {
                                            if selected.contains(song.id) { selected.remove(song.id) }
                                            else { selected.insert(song.id) }
                                        }
                                }
                                AlbumArt(title: song.title, image: state.artwork(for: song), size: 44)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(song.title).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                                    Text(song.artist).font(.caption).foregroundStyle(Theme.sub)
                                }
                                Spacer()
                                Text(song.durationText).font(.caption.monospacedDigit()).foregroundStyle(Theme.sub)
                            }
                            .padding(12)
                            .background(Theme.card)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .contentShape(Rectangle())
                            .onTapGesture {
                                if editing {
                                    if selected.contains(song.id) { selected.remove(song.id) }
                                    else { selected.insert(song.id) }
                                } else {
                                    state.play(song)
                                }
                            }
                        }
                        if songs.isEmpty {
                            Text("该分类还没有音乐").foregroundStyle(Theme.sub)
                                .frame(maxWidth: .infinity).padding(.vertical, 50)
                        }
                    }
                    .padding(.horizontal, 20)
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
                            Label("删除所选 \(selected.count) 首", systemImage: "trash")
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
    }
}

private struct CategoryRow: View {
    let category: Category
    let isCurrent: Bool
    let onTap: () -> Void
    let onEnter: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            // 点击名称进入
            Button(action: onTap) {
                HStack(spacing: 12) {
                    Image(systemName: "folder.fill")
                        .font(.title3).foregroundStyle(isCurrent ? Theme.accent : Theme.sub)
                        .frame(width: 34, height: 34)
                        .background(isCurrent ? Theme.accent.opacity(0.15) : Theme.card2)
                        .clipShape(RoundedRectangle(cornerRadius: 9))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(category.name).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                        Text("\(category.songs.count) 首歌曲 · 点击进入").font(.caption).foregroundStyle(Theme.sub)
                    }
                    Spacer()
                    if isCurrent {
                        Text("已进入").font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.green)
                            .padding(.horizontal, 9).padding(.vertical, 4)
                            .background(Theme.green.opacity(0.12)).clipShape(Capsule())
                    }
                }
            }
            .buttonStyle(.plain)
            // 设为当前
            Button(action: onEnter) {
                Image(systemName: "arrow.right.circle")
                    .font(.title3).foregroundStyle(Theme.accent)
                    .frame(width: 32, height: 32)
                    .background(Theme.accent.opacity(0.1)).clipShape(Circle())
            }
            // 删除（空分类才可删）
            Button(action: onDelete) {
                Image(systemName: "trash")
                    .font(.subheadline).foregroundStyle(category.songs.isEmpty ? Theme.red : Theme.sub.opacity(0.5))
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
