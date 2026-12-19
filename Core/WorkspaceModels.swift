import Foundation

struct SavedPattern: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var designer = ""
    var category = ProjectIcon.other
    var difficulty = ""
    var notes = ""
    var createdAt = Date()
    var filename: String
    var imageFilename: String? = nil
    var guide: PatternGuide? = nil
    var isPDF: Bool { filename.lowercased().hasSuffix(".pdf") }
}

struct YarnEntry: Identifiable, Codable, Equatable {
    var id = UUID()
    var name = ""
    var brand = ""
    var colourway = ""
    var dyeLot = ""
    var fibre = ""
    var weight = ""
    var skeins = 1.0
    var gramsPerSkein = 50.0
    var metresPerSkein = 0.0
    var location = ""
    var notes = ""
    var photoFilename: String? = nil
    var projectID: UUID? = nil
    var gramsRemaining: Double { skeins * gramsPerSkein }
}

struct UserPreferences: Codable, Equatable {
    var name = "Jan"
    var sundayReminder = false
    var simpleLockScreenTimer = false
}

struct KnittingSession: Identifiable, Codable, Equatable {
    var id = UUID()
    var projectID: UUID
    var start: Date
    var end: Date
}

struct RowEvent: Identifiable, Codable, Equatable {
    var id = UUID()
    var projectID: UUID
    var sourceID: UUID
    var date: Date
    var delta: Int
}

struct WeekSummary: Equatable {
    var start: Date
    var end: Date
    var seconds: TimeInterval = 0
    var rows = 0
    var days = 0
}

enum KnittingStatistics {
    /// Monday through Sunday, using local calendar boundaries (including DST).
    static func week(containing date: Date, calendar: Calendar = .current) -> DateInterval {
        var cal = calendar
        cal.firstWeekday = 2
        cal.minimumDaysInFirstWeek = 4
        return cal.dateInterval(of: .weekOfYear, for: date)!
    }
    static func summary(data: AppData, weekStart: Date, now: Date = Date(), calendar: Calendar = .current)
        -> WeekSummary
    {
        let interval = week(containing: weekStart, calendar: calendar)
        let cutoff = min(interval.end, now)
        var result = WeekSummary(start: interval.start, end: interval.end)
        var sessions = data.sessions ?? []
        for project in data.projects where project.clock.isRunning {
            if let start = project.statisticsSessionStart {
                sessions.append(KnittingSession(projectID: project.id, start: start, end: now))
            }
        }
        for session in sessions {
            result.seconds += max(0, min(session.end, cutoff).timeIntervalSince(max(session.start, interval.start)))
        }
        result.rows = max(
            0,
            (data.rowEvents ?? []).filter { $0.date >= interval.start && $0.date < interval.end && $0.date <= now }
                .reduce(0) { $0 + $1.delta })
        var date = interval.start
        let logged = Set(data.knittingDays ?? [])
        while date < interval.end && date <= now {
            if logged.contains(KnittingStreak.dayKey(date, calendar: calendar)) { result.days += 1 }
            guard let next = calendar.date(byAdding: .day, value: 1, to: date), next > date else { break }
            date = next
        }
        return result
    }
}

extension AppData {
    var allMediaFiles: [String] {
        projects.flatMap(\.mediaFiles) + (patterns ?? []).compactMap(\.imageFilename)
            + (patterns ?? []).filter { !$0.isPDF }.map(\.filename) + (yarns ?? []).compactMap(\.photoFilename)
    }
    var allPatternFiles: [String] {
        Array(Set(projects.compactMap { $0.pattern?.filename } + (patterns ?? []).filter(\.isPDF).map(\.filename)))
    }

    /// Called on the first load of v1/v2 data. Do not invent historical activity.
    mutating func migrateWorkspace(at now: Date = Date()) {
        if statisticsSince == nil {
            statisticsSince = now
            for i in projects.indices { projects[i].statisticsSessionStart = projects[i].clock.isRunning ? now : nil }
        }
        var saved = patterns ?? []
        for project in projects where schemaVersion < 3 {
            if let guide = project.pattern, !saved.contains(where: { $0.filename == guide.filename }) {
                saved.append(
                    SavedPattern(
                        title: guide.displayName, category: project.icon ?? .other, filename: guide.filename,
                        guide: guide))
            }
            for chart in project.charts ?? [] {
                if let filename = chart.imageFilename, !saved.contains(where: { $0.filename == filename }) {
                    saved.append(
                        SavedPattern(
                            title: chart.name, category: project.icon ?? .other, filename: filename,
                            imageFilename: filename))
                }
            }
        }
        patterns = saved
        for p in projects.indices {
            for c in projects[p].counters.indices where projects[p].counters[c].countsTowardStatistics == nil {
                projects[p].counters[c].countsTowardStatistics = c == 0
            }
        }
        schemaVersion = 3
    }

    /// Record completed sessions whenever any screen stops, resets or switches a timer.
    mutating func reconcileTimers(previous: AppData, at now: Date = Date()) {
        for old in previous.projects where old.clock.isRunning {
            let next = projects.first { $0.id == old.id }
            if next?.clock.startedAt != old.clock.startedAt {
                if let start = old.statisticsSessionStart, now > start {
                    sessions = (sessions ?? []) + [KnittingSession(projectID: old.id, start: start, end: now)]
                }
            }
        }
        for i in projects.indices {
            let old = previous.projects.first { $0.id == projects[i].id }
            if !projects[i].clock.isRunning {
                projects[i].statisticsSessionStart = nil
            } else if old?.clock.startedAt != projects[i].clock.startedAt || projects[i].statisticsSessionStart == nil {
                projects[i].statisticsSessionStart = now
            }
        }
    }

    mutating func logRows(projectID: UUID, sourceID: UUID, delta: Int, at date: Date = Date()) {
        guard delta != 0 else { return }
        // Attribute an undo to the original row, even after local midnight.
        if delta == -1,
            let last = rowEvents?.lastIndex(where: {
                $0.projectID == projectID && $0.sourceID == sourceID && $0.date <= date
            }), rowEvents?[last].delta == 1
        {
            rowEvents?.remove(at: last)
            return
        }
        if rowEvents == nil { rowEvents = [] }
        rowEvents?.append(RowEvent(projectID: projectID, sourceID: sourceID, date: date, delta: delta))
    }
}
