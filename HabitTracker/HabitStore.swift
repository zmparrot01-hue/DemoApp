//
//  HabitStore.swift
//  HabitTracker
//
//  数据持久化（UserDefaults）
//

import Foundation

class HabitStore: ObservableObject {
    @Published var habits: [Habit] = [] {
        didSet { save() }
    }

    private let key = "habit_tracker_data_v1"

    init() {
        load()
        if habits.isEmpty {
            habits = [
                Habit(name: "早起", emoji: "🌅", streak: 3),
                Habit(name: "喝水 2L", emoji: "💧", streak: 7),
                Habit(name: "阅读 30 分钟", emoji: "📚", streak: 1),
            ]
        }
    }

    func add(name: String, emoji: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        habits.append(Habit(name: trimmed, emoji: emoji.isEmpty ? "⭐️" : emoji))
    }

    func delete(at offsets: IndexSet) {
        habits.remove(atOffsets: offsets)
    }

    func checkIn(_ habit: Habit) {
        guard let idx = habits.firstIndex(where: { $0.id == habit.id }) else { return }
        guard !habits[idx].isCheckedInToday else { return }
        habits[idx].checkInDates.append(Date())
        habits[idx].streak += 1
    }

    private func save() {
        if let data = try? JSONEncoder().encode(habits) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([Habit].self, from: data) else { return }
        habits = decoded
    }
}
