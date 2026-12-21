//
//  Habit.swift
//  HabitTracker
//
//  数据模型
//

import Foundation

struct Habit: Identifiable, Codable, Equatable {
    let id: UUID
    var name: String
    var emoji: String
    var streak: Int
    var checkInDates: [Date]

    init(id: UUID = UUID(), name: String, emoji: String, streak: Int = 0, checkInDates: [Date] = []) {
        self.id = id
        self.name = name
        self.emoji = emoji
        self.streak = streak
        self.checkInDates = checkInDates
    }

    /// 今天是否已打卡
    var isCheckedInToday: Bool {
        guard let last = checkInDates.max() else { return false }
        return Calendar.current.isDateInToday(last)
    }
}
