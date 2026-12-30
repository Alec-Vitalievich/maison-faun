import Foundation

struct CastOn: Codable, Equatable {
    var count = 0
    var target: Int?
    mutating func add(_ delta: Int) {
        guard (-10...10).contains(delta) else { return }
        count = max(0, min(999_999, count + delta))
    }
    func validate() throws {
        guard (0...999_999).contains(count), target.map({ (1...999_999).contains($0) }) ?? true else {
            throw PurlError.message("Check the cast-on count and target.")
        }
    }
}

extension GuideStep {
    func validateProgress() throws {
        try castOn?.validate()
        guard (0...999_999).contains(checkpoint ?? 0), (0...999_999).contains(rowsWorked ?? 0), (1...999_999).contains(rowGoal ?? 1),
            (1...999).contains(chartPasses ?? 1),
            rowRepeat.map({ $0.first >= 1 && $0.first <= $0.last && $0.last <= 9_999 }) ?? true
        else { throw PurlError.message("Check the section progress.") }
    }
    func target(in charts: [KnittingChart]) -> Int? {
        if let chart = charts.first(where: { $0.id == chartID }) {
            return openEnded == true ? nil : chart.rows * (chartPasses ?? 1)
        }
        return rowGoal
    }
    // One chart may appear in several sections. The picture and legend are
    // shared, while each section keeps an independent position.
    func displayChart(in charts: [KnittingChart]) -> KnittingChart? {
        guard var chart = charts.first(where: { $0.id == chartID }) else { return nil }
        let done = rowsWorked ?? 0
        let goal = target(in: charts) ?? .max
        let cursor = min(done, goal - 1)
        chart.currentRow = 1 + cursor % chart.rows
        chart.repeatNumber = 1 + cursor / chart.rows
        chart.finished = done >= goal || isComplete
        chart.currentStitch = 0
        return chart
    }
}

extension PatternGuide {
    var active: GuideStep? {
        steps.first { $0.id == activeStepID } ?? steps.first { !$0.isComplete } ?? steps.last
    }
    mutating func finish(_ id: UUID) {
        guard let i = steps.firstIndex(where: { $0.id == id }) else { return }
        steps[i].isComplete = true
        activeStepID =
            steps.dropFirst(i + 1).first(where: { !$0.isComplete })?.id ?? steps.first(where: { !$0.isComplete })?.id
            ?? id
    }
}

extension KnittingProject {
    var rowCounter: RowCounter? {
        counters.enumerated().first { $0.element.countsTowardStatistics ?? ($0.offset == 0) }?.element
    }
    // Dedicated counters represent the current row. A shared Rows counter
    // remains a cumulative total across sections.
    func dedicatedCounter(for step: GuideStep) -> RowCounter? {
        guard step.castOn == nil else { return nil }
        if let id = step.sectionCounterID, let c = counters.first(where: { $0.id == id }) { return c }
        func key(_ value: String) -> String {
            value.folding(
                options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX")
            )
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: " ")
        }
        let title = key(step.title)
        guard !title.isEmpty else { return nil }
        let matches = counters.filter { key($0.name) == title }
        if matches.count == 1 { return matches.first }
        return matches.first { $0.id == selectedCounterID }
    }

    var guideCounter: RowCounter? {
        guard let step = pattern?.active, step.castOn == nil else { return nil }
        if let match = dedicatedCounter(for: step) { return match }
        let reserved = Set((pattern?.steps ?? []).compactMap { dedicatedCounter(for: $0)?.id })
        return counters.enumerated().first {
            !reserved.contains($0.element.id) && ($0.element.countsTowardStatistics ?? ($0.offset == 0))
        }?.element
    }

    var guideRow: Int? {
        guard let step = pattern?.active, step.castOn == nil else { return nil }
        let limit = step.target(in: charts ?? []) ?? 999_999
        return min(limit, (step.rowsWorked ?? 0) + 1)
    }

    var showingGuideCounter: Bool {
        linkRowsToGuide != false && guideCounter != nil && selectedCounter?.id == guideCounter?.id
    }

    var displayCount: Int {
        if showingGuideCounter, let row = guideRow { return row }
        return selectedCounter?.value ?? 0
    }

    /// A counter named after two sections, such as two sleeves, counts for whichever is being knitted.
    /// Moving to the other section shows that section's own row, not where the last one ended.
    private func isBorrowed(_ counter: RowCounter, by step: GuideStep) -> Bool {
        (pattern?.steps ?? []).contains {
            $0.id != step.id && dedicatedCounter(for: $0)?.id == counter.id
        }
    }

    /// Links the current section to a counter you pick. Picking the one it already uses changes nothing.
    mutating func linkGuide(to id: UUID) {
        guard let step = pattern?.active, let i = pattern?.steps.firstIndex(where: { $0.id == step.id }) else { return }
        linkRowsToGuide = true
        if guideCounter?.id != id {
            // The shared row counter is a running total, so it must not become this section's row.
            pattern?.steps[i].sectionCounterID = nil
            if guideCounter?.id != id { pattern?.steps[i].sectionCounterID = id }
        }
        alignGuide(select: true, newSection: true)
    }

    mutating func alignGuide(select: Bool, newSection: Bool = false) {
        guard review?.completedAt == nil, linkRowsToGuide != false,
            let step = pattern?.active, step.castOn == nil,
            let i = pattern?.steps.firstIndex(where: { $0.id == step.id })
        else { return }
        if let match = dedicatedCounter(for: step), let c = counters.firstIndex(where: { $0.id == match.id }) {
            pattern?.steps[i].sectionCounterID = match.id
            let limit = step.target(in: charts ?? []) ?? 999_999
            if !step.isComplete && (step.rowsWorked ?? 0) < limit {
                if newSection && isBorrowed(match, by: step) {
                    counters[c].value = min(limit, (step.rowsWorked ?? 0) + 1)
                } else if match.value > 0 {
                    pattern?.steps[i].rowsWorked = min(match.value - 1, limit)
                } else if (step.rowsWorked ?? 0) > 0 && match.lastTap == nil {
                    counters[c].value = min(limit, (step.rowsWorked ?? 0) + 1)
                } else {
                    pattern?.steps[i].rowsWorked = 0
                }
            }
        } else if counters.isEmpty {
            counters.append(RowCounter(name: "Rows", countsTowardStatistics: true))
        } else if guideCounter == nil {
            counters.append(RowCounter(name: step.title.isEmpty ? "Rows" : String(step.title.prefix(200)), countsTowardStatistics: true))
            pattern?.steps[i].sectionCounterID = counters.last?.id
            counters[counters.count - 1].value = min(999_999, (step.rowsWorked ?? 0) + 1)
        }
        if select { selectedCounterID = guideCounter?.id }
    }

    /// Brings the guide up to date when the app opens, and keeps the counter the user last chose.
    mutating func openGuide() {
        alignGuide(select: !counters.contains { $0.id == selectedCounterID })
    }

    mutating func chooseCounter(_ id: UUID) {
        selectedCounterID = id
        guard linkRowsToGuide != false, guideCounter?.id != id,
            let match = pattern?.steps.first(where: { !$0.isComplete && dedicatedCounter(for: $0)?.id == id })
        else { return }
        pattern?.activeStepID = match.id
        alignGuide(select: true, newSection: true)
    }

    var lastUsed: Date {
        let lastTap = counters.compactMap { $0.lastTap?.date }.max() ?? createdAt
        return [createdAt, lastTap, recentUse, clock.startedAt, review?.completedAt].compactMap { $0 }.max()
            ?? createdAt
    }
    var status: String {
        if review?.completedAt != nil { return "Finished" }
        if onHold == true && !clock.isRunning { return "On hold" }
        return clock.isRunning ? "Knitting" : "In progress"
    }
    var completion: Double? {
        if review?.completedAt != nil { return 1 }
        if let guide = pattern, !guide.steps.isEmpty {
            let fraction = guide.steps.reduce(0.0) { total, step in
                if step.isComplete { return total + 1 }
                if let cast = step.castOn, let target = cast.target ?? guide.sizing?.castTarget(step) {
                    return total + min(1, Double(cast.count) / Double(target))
                }
                if let goal = step.target(in: charts ?? []) {
                    return total + min(1, Double(step.rowsWorked ?? 0) / Double(goal))
                }
                return total
            }
            return fraction / Double(guide.steps.count)
        }
        if let c = rowCounter, let target = c.goal { return min(1, Double(c.value) / Double(target)) }
        return nil
    }
}

extension AppData {
    /// The same command serves the project counter and the Live Activity.
    /// Existing opt-outs keep their independent counter controls.
    mutating func countFromControl(projectID: UUID, counterID: UUID, delta: Int, now: Date = Date()) throws {
        if let index = projects.firstIndex(where: { $0.id == projectID }) {
            projects[index].alignGuide(select: false)
        }
        if let p = projects.first(where: { $0.id == projectID }), p.linkRowsToGuide != false,
            p.guideCounter?.id == counterID, let step = p.pattern?.active
        {
            guard step.castOn == nil else {
                throw PurlError.message(
                    "Use the cast-on tracker for stitches. Your row counter is linked to the guide.")
            }
            if delta > 0 && (step.isComplete || (step.rowsWorked ?? 0) >= (step.target(in: p.charts ?? []) ?? 999_999))
            {
                throw PurlError.message("This section is complete. Choose the next section in the guide.")
            }
            try workRow(projectID: projectID, stepID: step.id, delta: delta, at: now)
        } else {
            try applyCounterChange(projectID: projectID, counterID: counterID, delta: delta, now: now)
        }
    }

    mutating func workRow(projectID: UUID, stepID: UUID, delta: Int, at now: Date = Date()) throws {
        guard let p = projects.firstIndex(where: { $0.id == projectID }),
            projects[p].pattern?.active?.id == stepID
        else {
            throw PurlError.message("The section changed. Check the current row.")
        }
        projects[p].alignGuide(select: true)
        guard [-1, 1].contains(delta),
            var guide = projects[p].pattern, let i = guide.steps.firstIndex(where: { $0.id == stepID }),
            guide.steps[i].castOn == nil
        else { throw PurlError.message("Choose a knitting section first.") }
        try projects[p].requireActive()
        var step = guide.steps[i]
        guard !step.isComplete else {
            throw PurlError.message("Reopen this section in the guide before changing its rows.")
        }
        let next = (step.rowsWorked ?? 0) + delta
        guard
            next >= 0
                && (delta < 0 || next <= (step.target(in: projects[p].charts ?? []) ?? 999_999))
        else { return }
        if projects[p].linkRowsToGuide != false, let counter = projects[p].guideCounter {
            let dedicated = step.sectionCounterID == counter.id
            let limit = step.target(in: projects[p].charts ?? []) ?? 999_999
            if dedicated, let c = projects[p].counters.firstIndex(where: { $0.id == counter.id }) {
                // Completing the final row must not display a nonexistent row.
                let old = min(limit, (step.rowsWorked ?? 0) + 1)
                let new = min(limit, next + 1)
                projects[p].counters[c].value = old
                if old != new {
                    try applyCounterChange(projectID: projectID, counterID: counter.id, delta: delta, now: now, sectionID: stepID)
                } else {
                    projects[p].counters[c].lastTap = CounterTap(date: now, delta: delta)
                    if delta > 0 { recordKnitting(at: now) }
                }
                if old == new || !(counter.countsTowardStatistics ?? (c == 0)) {
                    logRows(projectID: projectID, sourceID: counter.id, delta: delta, at: now, sectionID: stepID)
                }
            } else {
                if delta > 0 && counter.value == 999_999 {
                    throw PurlError.message("The row counter has reached its limit.")
                }
                try applyCounterChange(projectID: projectID, counterID: counter.id, delta: delta, now: now, sectionID: stepID)
            }
        } else {
            logRows(projectID: projectID, sourceID: stepID, delta: delta, at: now, sectionID: stepID)
            if delta > 0 { recordKnitting(at: now) }
        }
        if delta < 0 && (step.checkpoint ?? 0) > next { step.checkpoint = nil }
        step.rowsWorked = next
        step.lastWorkedAt = now
        step.isComplete = false
        guide.steps[i] = step
        guide.activeStepID = stepID
        projects[p].pattern = guide
        projects[p].recentUse = now
    }

    func latestSession(for id: UUID? = nil) -> KnittingSession? {
        (sessions ?? []).filter { id == nil || $0.projectID == id }.max { $0.end < $1.end }
    }

    /// Only the difference is applied. Preserve pre-history hours, manual
    /// adjustments, counter events and a currently running session.
    mutating func correct(_ original: KnittingSession, replacement: KnittingSession?, now: Date = Date()) throws {
        guard let i = sessions?.firstIndex(where: { $0.id == original.id }), sessions?[i] == original else {
            throw PurlError.message("This session has changed. Open it again before editing.")
        }
        if let replacement {
            guard replacement.projectID == original.projectID, replacement.id == original.id,
                replacement.end > replacement.start, replacement.end <= now
            else {
                throw PurlError.message("Choose a valid start and end in the past.")
            }
            let intersects = (sessions ?? []).contains {
                $0.id != original.id && $0.start < replacement.end && $0.end > replacement.start
            }
            guard !intersects && !projects.contains(where: { ($0.clock.startedAt ?? .distantFuture) < replacement.end })
            else {
                throw PurlError.message("This overlaps another session. Adjust the start or end time.")
            }
        }
        let difference = (replacement?.duration ?? 0) - original.duration
        if let p = projects.firstIndex(where: { $0.id == original.projectID }) {
            projects[p].clock.accumulated = max(0, projects[p].clock.accumulated + difference)
        }
        if let replacement { sessions?[i] = replacement } else { sessions?.remove(at: i) }
    }
}

extension KnittingSession {
    var duration: TimeInterval { max(0, end.timeIntervalSince(start)) }
}

extension KnittingProject {
    func requireActive() throws {
        if review?.completedAt != nil {
            throw PurlError.message(
                "This project is finished. Hold its card and choose Move to In Progress to keep knitting.")
        }
    }

    var sectionAtEnd: Bool {
        guard let step = pattern?.active else { return false }
        return step.isComplete || (step.rowsWorked ?? 0) >= (step.target(in: charts ?? []) ?? 999_999)
    }

    var currentInstruction: String? {
        guard let step = pattern?.active else { return nil }
        if sectionAtEnd { return "Section complete · Choose the next section" }
        let chart = step.displayChart(in: charts ?? [])
        let row = chart?.currentRow ?? step.repeatProgress(in: charts ?? [])?.row ?? guideRow ?? 1
        let text = (pattern?.wording(step.instruction) ?? step.instruction).trimmingCharacters(in: .whitespacesAndNewlines)
        if let line = PatternPlan.rowText(text, row: row) { return line }
        if let written = chart?.writtenRow { return written }
        if text.range(of: #"(?im)^\s*(row|round|rnd)s?\.?\s*\d"#, options: .regularExpression) != nil {
            return "Check full instructions for row \(row)"
        }
        if text.isEmpty { return chart == nil ? nil : "Open chart for row \(row)" }
        return text
    }

    var liveRow: String? {
        guard showingGuideCounter, let row = guideRow else { return nil }
        let progress = pattern?.active?.repeatProgress(in: charts ?? [])
        if sectionAtEnd {
            let done = progress.flatMap { $0.completed > 1 ? "All \($0.completed) repeats done" : nil }
            return (done ?? "Section complete") + " · Open guide to continue"
        }
        let line = currentInstruction ?? "Check guide"
        // A single pass needs no repeat number. Otherwise the row is the one printed in the pattern.
        let place = progress.flatMap { $0.total == 1 ? nil : "\($0.title), row \($0.row) · " } ?? "Row \(row) · "
        let message = place + line.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return message.count > 160 ? String(message.prefix(159)) + "…" : message
    }
}

extension KnittingChart {
    var writtenRow: String? {
        guard detectionReviewed != false else { return nil }
        var runs: [(String, Int)] = []
        for column in activeColumns {
            guard let s = symbol(row: currentRow, column: column) else { return nil }
            let word = (rightSide ? s.instruction : s.wrongSideInstruction).trimmingCharacters(
                in: .whitespacesAndNewlines)
            guard !word.isEmpty else { return nil }
            if runs.last?.0 == word { runs[runs.count - 1].1 += 1 } else { runs.append((word, 1)) }
        }
        guard !runs.isEmpty else { return nil }
        return runs.map { word, count in
            for (verb, short) in [("Knit 1", "K"), ("Purl 1", "P")] {
                if word == verb { return short + String(count) }
                if word.hasPrefix(verb + " with colour ") {
                    return String(word.dropFirst((verb + " with colour ").count)) + " " + short + String(count)
                }
            }
            return count == 1 ? word : "\(word) ×\(count)"
        }.joined(separator: ", ")
    }
}

extension AppData {
    /// A checkpoint is a number of finished rows within this section, never a project-wide total.
    mutating func rewind(projectID: UUID, section: UUID, from expected: Int, to target: Int, now: Date = Date()) throws {
        guard let p = projects.firstIndex(where: { $0.id == projectID }),
              let step = projects[p].pattern?.active, step.id == section, !step.isComplete,
              step.castOn == nil, step.rowsWorked == expected, target >= 0, target < expected,
              let i = projects[p].pattern?.steps.firstIndex(where: { $0.id == section }) else {
            throw PurlError.message("This section changed. Check the current row and try again.")
        }
        try projects[p].requireActive()
        let count = expected - target
        var source = section
        if projects[p].linkRowsToGuide != false, let counter = projects[p].guideCounter,
           let c = projects[p].counters.firstIndex(where: { $0.id == counter.id }) {
            source = counter.id
            let dedicated = projects[p].dedicatedCounter(for: step)?.id == source
            let limit = step.target(in: projects[p].charts ?? []) ?? 999_999
            let next = dedicated ? min(limit, target + 1) : max(0, counter.value - count)
            projects[p].counters[c].value = next
            projects[p].counters[c].lastTap = CounterTap(date: now, delta: -1)
            pendingReminders?.removeAll { $0.projectID == projectID && $0.counterID == source && $0.row > next }
        }
        // Remove the original events in one pass, including rows worked before midnight.
        var remaining = count
        if let events = rowEvents {
            var keep = [RowEvent]()
            for event in events.reversed() {
                if remaining > 0, event.projectID == projectID, event.delta == 1,
                   event.sectionID.map({ $0 == section }) ?? (event.sourceID == source) {
                    remaining -= 1
                } else { keep.append(event) }
            }
            rowEvents = Array(keep.reversed())
        }
        projects[p].recentUse = now
        projects[p].pattern?.steps[i].rowsWorked = target
        projects[p].pattern?.steps[i].lastWorkedAt = now
        if (step.checkpoint ?? 0) > target { projects[p].pattern?.steps[i].checkpoint = nil }
    }

    mutating func putAside(_ id: UUID, at now: Date = Date()) {
        guard let i = projects.firstIndex(where: { $0.id == id }) else { return }
        var project = projects.remove(at: i)
        project.clock.pause(at: now)
        project.statisticsSessionStart = nil
        deletedProjects = [project] + (deletedProjects ?? [])
        pendingReminders?.removeAll { $0.projectID == id }
    }
}
