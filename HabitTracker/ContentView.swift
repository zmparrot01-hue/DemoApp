//
//  ContentView.swift
//  HabitTracker
//
//  主界面：习惯列表 + 打卡 + 新增
//

import SwiftUI

struct ContentView: View {
    @EnvironmentObject var store: HabitStore
    @State private var showingAdd = false
    @State private var newName = ""
    @State private var newEmoji = "⭐️"

    var body: some View {
        NavigationStack {
            List {
                ForEach(store.habits) { habit in
                    HabitRow(habit: habit) {
                        store.checkIn(habit)
                    }
                }
                .onDelete { store.delete(at: $0) }
            }
            .navigationTitle("习惯打卡")
            .toolbar {
                Button {
                    showingAdd = true
                } label: {
                    Image(systemName: "plus")
                }
            }
            .sheet(isPresented: $showingAdd) {
                addView
            }
        }
    }

    private var addView: some View {
        NavigationStack {
            Form {
                Section("名称") {
                    TextField("例如：健身", text: $newName)
                }
                Section("图标") {
                    HStack(spacing: 12) {
                        ForEach(["⭐️", "🏃", "🥗", "🧘", "💤", "🎯"], id: \.self) { e in
                            Button {
                                newEmoji = e
                            } label: {
                                Text(e)
                                    .font(.title2)
                                    .padding(6)
                                    .background(newEmoji == e ? Color.blue.opacity(0.2) : Color.clear)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                        }
                    }
                }
            }
            .navigationTitle("新习惯")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("添加") {
                        store.add(name: newName, emoji: newEmoji)
                        newName = ""
                        showingAdd = false
                    }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showingAdd = false }
                }
            }
        }
    }
}

private struct HabitRow: View {
    let habit: Habit
    let checkIn: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Text(habit.emoji).font(.title)
            VStack(alignment: .leading, spacing: 4) {
                Text(habit.name).font(.headline)
                Text("连续 \(habit.streak) 天").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button(action: checkIn) {
                Text(habit.isCheckedInToday ? "已打卡" : "打卡")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(habit.isCheckedInToday ? Color.green.opacity(0.15) : Color.blue)
                    .foregroundStyle(habit.isCheckedInToday ? .green : .white)
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(habit.isCheckedInToday)
        }
        .padding(.vertical, 6)
    }
}

#Preview {
    ContentView().environmentObject(HabitStore())
}
