import Foundation

enum ActivityPeriod: String, CaseIterable {
    case day = "Day"
    case week = "Week"
    case month = "Month"
    var component: Calendar.Component {
        switch self {
        case .day: return .day
        case .week: return .weekOfYear
        case .month: return .month
        }
    }
}

struct ActivityBucket: Identifiable {
    var start: Date
    var end: Date
    var id: Date { start }
    var seconds: TimeInterval = 0
    var rows = 0
    var projects = Set<UUID>()
    var sessions = Set<UUID>()
}

struct ActivityReport {
    var period: ActivityPeriod
    var interval: DateInterval
    var buckets: [ActivityBucket]
    var seconds: TimeInterval { buckets.reduce(0) { $0 + $1.seconds } }
    var rows: Int { max(0, buckets.reduce(0) { $0 + $1.rows }) }
    var projects: Int { Set(buckets.flatMap(\.projects)).count }
    var sessions: Int { Set(buckets.flatMap(\.sessions)).count }
    var days: Int
    var best: ActivityBucket? { buckets.filter { $0.seconds > 0 }.max { $0.seconds < $1.seconds } }
    var duration: String { Self.duration(seconds) }
    static func duration(_ value: TimeInterval) -> String {
        let s = Int(min(315_576_000, max(0, value.rounded(.down))))
        if s < 60 { return "\(s)s" }
        return s >= 3600 ? "\(s / 3600)h \(s / 60 % 60)m" : "\(s / 60)m"
    }

    init(
        data: AppData, period: ActivityPeriod, date: Date, projectID: UUID? = nil,
        now: Date = Date(), calendar: Calendar = .current
    ) {
        self.period = period
        let range =
            period == .week
            ? KnittingStatistics.week(containing: date, calendar: calendar)
            : calendar.dateInterval(of: period.component, for: date) ?? DateInterval(start: date, duration: 86400)
        interval = range
        var bins = [ActivityBucket]()
        var t = range.start
        while t < range.end {
            // Hourly bins on clock-change days are real elapsed hours.
            let next =
                period == .day
                ? t.addingTimeInterval(3600) : (calendar.date(byAdding: .day, value: 1, to: t) ?? range.end)
            guard next > t else { break }
            bins.append(ActivityBucket(start: t, end: min(next, range.end)))
            t = next
        }
        var history = data.sessions ?? []
        for p in data.projects where p.clock.isRunning {
            if let start = p.statisticsSessionStart ?? p.clock.startedAt {
                history.append(KnittingSession(projectID: p.id, start: start, end: now))
            }
        }
        for s in history where projectID == nil || projectID == s.projectID {
            let from = max(s.start, range.start)
            let to = min(s.end, range.end, now)
            guard to > from else { continue }
            for i in bins.indices where bins[i].start < to && bins[i].end > from {
                let value = min(to, bins[i].end).timeIntervalSince(max(from, bins[i].start))
                bins[i].seconds += value
                bins[i].sessions.insert(s.id)
                bins[i].projects.insert(s.projectID)
            }
        }
        for e in data.rowEvents ?? [] where projectID == nil || projectID == e.projectID {
            guard e.date >= range.start, e.date < range.end, e.date <= now,
                let i = bins.firstIndex(where: { $0.start <= e.date && e.date < $0.end })
            else { continue }
            bins[i].rows += e.delta
            bins[i].projects.insert(e.projectID)
        }
        buckets = bins
        days = Set(bins.filter { $0.seconds > 0 || $0.rows > 0 }.map { calendar.startOfDay(for: $0.start) }).count
    }
}

extension AppData {
    func activeDays(projectID: UUID, now: Date, calendar: Calendar = .current) -> Int {
        var days = Set(
            (rowEvents ?? []).filter { $0.projectID == projectID && $0.delta > 0 && $0.date <= now }.map {
                calendar.startOfDay(for: $0.date)
            })
        var history = (sessions ?? []).filter { $0.projectID == projectID }
        if let project = projects.first(where: { $0.id == projectID }), let start = project.clock.startedAt {
            history.append(
                KnittingSession(projectID: projectID, start: project.statisticsSessionStart ?? start, end: now))
        }
        for entry in history where entry.end > entry.start {
            var day = calendar.startOfDay(for: entry.start)
            let end = min(entry.end, now, entry.start.addingTimeInterval(315_576_000))
            while day < end {
                days.insert(day)
                guard let next = calendar.date(byAdding: .day, value: 1, to: day), next > day else { break }
                day = next
            }
        }
        return days.count
    }
}
