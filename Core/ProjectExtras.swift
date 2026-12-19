import Foundation

enum ProjectIcon: String, Codable, CaseIterable, Identifiable {
    case sweater, cardigan, scarf, beanie, socks, mittens, shawl, blanket, toy, other
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    // Custom garment outlines are drawn by ProjectIconView; no unsupported
    // system symbol names or external icon dependency is needed.
}

struct RowNote: Identifiable, Codable, Equatable {
    var id = UUID()
    var row: Int
    var text: String
    var repeatEvery: Int? = nil

    func matches(_ value: Int) -> Bool {
        guard value >= row else { return false }
        if let repeatEvery, repeatEvery > 0 { return (value - row) % repeatEvery == 0 }
        return value == row
    }
}

struct RowReminder: Identifiable, Codable, Equatable {
    var id = UUID()
    var projectID: UUID
    var counterID: UUID
    var counterName: String
    var row: Int
    var text: String
    var createdAt = Date()
}

enum MakeAgain: String, Codable, CaseIterable {
    case yes = "Yes"
    case maybe = "Maybe"
    case no = "No"
}

struct ProjectReview: Codable, Equatable {
    var rating = 4
    var difficulty = 3
    var makeAgain = MakeAgain.yes
    var notes = ""
    var completedAt: Date? = nil
    var completionOnly: Bool?
}

extension KnittingProject {
    mutating func setFinished(_ finished: Bool, at now: Date = Date()) {
        if finished {
            var reflection = review ?? ProjectReview(completionOnly: true)
            reflection.completedAt = reflection.completedAt ?? now
            review = reflection
            clock.pause(at: now)
            onHold = false
        } else {
            if review?.completedAt != nil { onHold = false }
            review?.completedAt = nil
        }
    }
}

enum KnittingStreak {
    // A day is recorded in the user's local calendar at the moment of an
    // explicit knitting action. Merely leaving a timer running adds no days.
    static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func totals(days: [String], now: Date = Date(), calendar: Calendar = .current) -> (current: Int, best: Int) {
        let unique = Set(days)
        var cursor = calendar.startOfDay(for: now)
        if !unique.contains(dayKey(cursor, calendar: calendar)) {
            cursor = calendar.date(byAdding: .day, value: -1, to: cursor) ?? cursor
        }
        var current = 0
        while unique.contains(dayKey(cursor, calendar: calendar)) {
            current += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = previous
        }
        let dates = unique.compactMap { key -> Date? in
            let numbers = key.split(separator: "-").compactMap { Int($0) }
            guard numbers.count == 3 else { return nil }
            return calendar.date(from: DateComponents(year: numbers[0], month: numbers[1], day: numbers[2]))
        }.sorted()
        var previous: Date?
        var run = 0
        var best = 0
        for date in dates {
            if let previous, calendar.dateComponents([.day], from: previous, to: date).day == 1 {
                run += 1
            } else {
                run = 1
            }
            best = max(best, run)
            previous = date
        }
        return (current, best)
    }
}
