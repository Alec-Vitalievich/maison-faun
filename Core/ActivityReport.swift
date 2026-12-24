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
    /// Every row of a project, including rows from before its history began, such as a count typed in.
    func totalRows(projectID: UUID) -> Int {
        let logged = (rowEvents ?? []).reduce(0) { $1.projectID == projectID ? $0 + $1.delta : $0 }
        let project = projects.first { $0.id == projectID }
        let counted = project?.rowCounter.flatMap { project?.rowsFinished(on: $0.id) } ?? 0
        return max(logged, counted)
    }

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

/// Rows per hour, worked out from saved taps and sessions. Nothing extra is stored.
struct KnittingPace: Equatable {
    /// Taps closer together than this are one catch-up, not separately knitted rows.
    static let catchUp: TimeInterval = 10
    /// Rows this many times slower or quicker than usual are breaks or missed taps.
    static let outlier = 5.0
    /// Eight rows cover a short pattern repeat and outvote a few odd ones.
    static let minimumRows = 8
    static let minimumTime: TimeInterval = 600
    /// Recent groups of taps, and how far back to look for them.
    static let recent = 30
    static let lookBack = 400

    var secondsPerRow: TimeInterval
    var rowsPerHour: Double { 3600 / secondsPerRow }

    /// Each row lasts from the previous tap to its own, counting only time on
    /// the clock. The median finds a usual row, rows far from it are set aside
    /// (such as a clock left on overnight) and the rest are averaged.
    /// Taps and spans are oldest first, and spans do not overlap.
    init?(taps: [Date], spans: [DateInterval]) {
        var groups: [(rows: Int, seconds: TimeInterval)] = []
        var finished: TimeInterval = 0
        var next = 0
        var previous: (date: Date, clock: TimeInterval, grouped: Bool)?
        for tap in taps {
            while next < spans.count, spans[next].end < tap {
                finished += spans[next].duration
                next += 1
            }
            // A tap with the clock off is not timed, and neither is the row after it.
            guard next < spans.count, spans[next].start <= tap else {
                previous = nil
                continue
            }
            let clock = finished + tap.timeIntervalSince(spans[next].start)
            if let previous {
                if previous.grouped, tap.timeIntervalSince(previous.date) < Self.catchUp {
                    groups[groups.count - 1].rows += 1
                    groups[groups.count - 1].seconds += clock - previous.clock
                } else {
                    groups.append((1, clock - previous.clock))
                }
            }
            previous = (tap, clock, previous != nil)
        }
        let timed = groups.filter { $0.seconds / Double($0.rows) >= Self.catchUp }.suffix(Self.recent)
        guard !timed.isEmpty else { return nil }
        let sorted = timed.map { $0.seconds / Double($0.rows) }.sorted()
        let usual = (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 2
        let steady = timed.filter {
            let each = $0.seconds / Double($0.rows)
            return each <= usual * Self.outlier && each >= usual / Self.outlier
        }
        let rows = steady.reduce(0) { $0 + $1.rows }
        let seconds = steady.reduce(0) { $0 + $1.seconds }
        // Too uneven to be useful when over a third of it had to be set aside.
        guard steady.count >= Self.minimumRows, steady.count * 3 >= timed.count * 2,
            seconds >= Self.minimumTime
        else { return nil }
        secondsPerRow = seconds / Double(rows)
    }

    var label: String {
        if rowsPerHour < 0.75 { return "Less than 1 row an hour" }
        let step = rowsPerHour < 10 ? 0.5 : 1.0
        let value = (rowsPerHour / step).rounded() * step
        let number = value == value.rounded() ? String(Int(value)) : String(value)
        return "About \(number) row\(value == 1 ? "" : "s") an hour"
    }

    func timeLeft(rows: Int) -> KnittingTimeLeft? {
        rows > 0 ? KnittingTimeLeft(seconds: Double(rows) * secondsPerRow) : nil
    }
}

/// Rounded more coarsely as it grows, so it never looks more certain than it is.
struct KnittingTimeLeft: Equatable {
    static let mostHours = 1000
    var minutes: Int

    init(seconds: TimeInterval) {
        let exact = min(max(0, seconds) / 60, Double(Self.mostHours * 60 + 600))
        let step: Double = exact < 60 ? 5 : exact < 300 ? 10 : exact < 6000 ? 60 : 600
        minutes = exact < 5 ? 0 : Int((exact / step).rounded() * step)
    }

    var text: String { phrase(hour: { "\($0)h" }, minute: { "\($0)m" }) }
    /// The same estimate in whole words for VoiceOver.
    var spoken: String {
        phrase(hour: { "\($0) hour\($0 == 1 ? "" : "s")" }, minute: { "\($0) minutes" })
    }

    private func phrase(hour: (Int) -> String, minute: (Int) -> String) -> String {
        if minutes == 0 { return "Less than \(minute(5)) left" }
        if minutes > Self.mostHours * 60 { return "More than \(hour(Self.mostHours)) left" }
        let parts = [minutes >= 60 ? hour(minutes / 60) : nil, minutes % 60 > 0 ? minute(minutes % 60) : nil]
        return "About \(parts.compactMap { $0 }.joined(separator: " ")) left"
    }
}

extension AppData {
    /// The recent pace of one counter, or of one guide section when it is not linked to a counter.
    func pace(projectID: UUID, sourceID: UUID, now: Date = Date()) -> KnittingPace? {
        guard let project = projects.first(where: { $0.id == projectID }) else { return nil }
        // Newest first, so long histories stop early. An undo cancels the row before it.
        var taps: [Date] = []
        var undone = 0
        for event in (rowEvents ?? []).reversed()
        where event.sourceID == sourceID && event.projectID == projectID && event.date <= now {
            if event.delta < 0 {
                undone += 1
            } else if undone > 0 {
                undone -= 1
            } else {
                taps.append(event.date)
                if taps.count == KnittingPace.lookBack { break }
            }
        }
        // Undos older than every remaining row cancel the first rows after them.
        taps.removeLast(min(undone, taps.count))
        taps.sort()
        guard taps.count > KnittingPace.minimumRows, let oldest = taps.first else { return nil }

        var history = (sessions ?? []).filter { $0.projectID == projectID && $0.end >= oldest && $0.end > $0.start }
            .map { DateInterval(start: $0.start, end: $0.end) }
        if project.clock.isRunning, let start = project.statisticsSessionStart ?? project.clock.startedAt, start < now {
            history.append(DateInterval(start: start, end: now))
        }
        var spans: [DateInterval] = []
        for span in history.sorted(by: { $0.start < $1.start }) {
            if let last = spans.last, span.start <= last.end {
                spans[spans.count - 1].end = max(last.end, span.end)
            } else {
                spans.append(span)
            }
        }
        return KnittingPace(taps: taps, spans: spans)
    }

    /// Time to a counter's goal. Nil without a goal, once it is reached, or before the pace is known.
    func timeLeft(projectID: UUID, counterID: UUID, now: Date = Date()) -> KnittingTimeLeft? {
        guard let project = projects.first(where: { $0.id == projectID }), project.review?.completedAt == nil,
            let counter = project.counters.first(where: { $0.id == counterID }),
            let goal = counter.goal, goal > counter.value
        else { return nil }
        return pace(projectID: projectID, sourceID: counterID, now: now)?.timeLeft(rows: goal - counter.value)
    }

    /// Time to the end of the guide's current section, when that section has a row or chart target.
    func sectionTimeLeft(projectID: UUID, now: Date = Date()) -> KnittingTimeLeft? {
        guard let project = projects.first(where: { $0.id == projectID }), project.review?.completedAt == nil,
            let step = project.pattern?.active, step.castOn == nil, !step.isComplete,
            let target = step.target(in: project.charts ?? []), target > (step.rowsWorked ?? 0)
        else { return nil }
        // Matches where workRow logs each row.
        let linked = project.linkRowsToGuide != false ? project.guideCounter?.id : nil
        return pace(projectID: projectID, sourceID: linked ?? step.id, now: now)?
            .timeLeft(rows: target - (step.rowsWorked ?? 0))
    }

    /// The pace of whatever was counted last in this project.
    func recentPace(projectID: UUID, now: Date = Date()) -> KnittingPace? {
        guard let last = rowEvents?.last(where: { $0.projectID == projectID && $0.delta > 0 && $0.date <= now })
        else { return nil }
        return pace(projectID: projectID, sourceID: last.sourceID, now: now)
    }
}
