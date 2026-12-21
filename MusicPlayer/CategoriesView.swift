//
//  CategoriesView.swift
//  MusicPlayer
//
//  音乐分类
//

import SwiftUI

struct CategoriesView: View {
    @EnvironmentObject var state: AppState
    @State private var showNewCategory = false
    @State private var newName = ""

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
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.green)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("当前已进入").font(.caption).foregroundStyle(Theme.sub)
                            Text(state.currentCategory?.name ?? "未进入分类")
                                .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                        }
                        Spacer()
                        Text(state.hasEnteredCategory ? "上传已解锁" : "上传未解锁")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(state.hasEnteredCategory ? Theme.green : Theme.sub)
                    }
                    .padding(14)
                    .background(Theme.green.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 14))

                    // 全部分类
                    HStack {
                        Text("全部分类 · \(state.categories.count) 个")
                            .font(.headline).foregroundStyle(.white)
                        Spacer()
                    }

                    VStack(spacing: 10) {
                        ForEach(state.categories) { cat in
                            CategoryRow(
                                category: cat,
                                isCurrent: state.currentCategoryId == cat.id,
                                onTap: { state.enterCategory(cat.id) },
                                onDelete: { state.deleteCategory(cat.id) }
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

                    // 删除所选分类
                    if let cur = state.currentCategory {
                        Button { state.deleteCategory(cur.id) } label: {
                            Label("删除所选分类「\(cur.name)」", systemImage: "trash")
                                .font(.subheadline.weight(.semibold)).foregroundStyle(.red)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(Color.red.opacity(0.08))
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                    }

                    Text("点击卡片即可切换并进入，进入后才能上传")
                        .font(.caption).foregroundStyle(Theme.sub.opacity(0.8))
                }
                .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 20)
            }
        }
        .sheet(isPresented: $showNewCategory) {
            newCategorySheet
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

private struct CategoryRow: View {
    let category: Category
    let isCurrent: Bool
    let onTap: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onTap) {
                HStack(spacing: 12) {
                    Image(systemName: "folder.fill")
                        .font(.title3).foregroundStyle(isCurrent ? Theme.accent : Theme.sub)
                        .frame(width: 34, height: 34)
                        .background(isCurrent ? Theme.accent.opacity(0.15) : Theme.card2)
                        .clipShape(RoundedRectangle(cornerRadius: 9))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(category.name).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                        Text("\(category.songs.count) 首歌曲").font(.caption).foregroundStyle(Theme.sub)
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
            Button(action: onDelete) {
                Image(systemName: "trash")
                    .font(.subheadline).foregroundStyle(.red)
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
