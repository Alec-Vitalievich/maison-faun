import Foundation

extension SavedPattern {
    /// The checked sections and charts are ready, so a new project can start without another scan.
    var isReady: Bool { !(guide?.steps ?? []).isEmpty }

    /// Keeps a checked guide with the pattern, without anyone's progress in it.
    mutating func keep(_ source: PatternGuide, charts used: [KnittingChart]) {
        guard isPDF, source.filename == filename else { return }
        var guide = source
        guide.previousSteps = nil
        guide.activeStepID = nil
        guide.sizeNote = ""
        guide.sizing?.selection = nil
        for i in guide.steps.indices { guide.steps[i].clearProgress() }
        // Sized repeat counts go back to waiting for a size.
        if source.sizing?.selection != nil { guide.resize(from: source.sizing) }
        let linked = Set(guide.steps.compactMap(\.chartID))
        self.guide = guide
        charts = used.filter { linked.contains($0.id) || $0.sourcePage != nil }.map {
            var chart = $0
            chart.startAgain()
            return chart
        }
    }

    /// A fresh guide and charts. New IDs let one project hold the same pattern twice.
    func copyForProject(sizing: PatternSizing? = nil) -> (guide: PatternGuide, charts: [KnittingChart])? {
        guard var guide, isReady else { return nil }
        var ids: [UUID: UUID] = [:]
        let copies = (charts ?? []).map { original -> KnittingChart in
            var chart = original
            chart.id = UUID()
            ids[original.id] = chart.id
            chart.startAgain()
            return chart
        }
        for i in guide.steps.indices {
            guide.steps[i].id = UUID()
            guide.steps[i].clearProgress()
            guide.steps[i].chartID = guide.steps[i].chartID.flatMap { ids[$0] }
        }
        guide.displayName = title
        if let sizing {
            let old = guide.sizing
            guide.sizing = sizing
            guide.resize(from: old)
        }
        return (guide, copies)
    }

    static func designers(_ patterns: [SavedPattern]) -> [String] {
        var seen = Set<String>()
        return patterns.sorted { $0.createdAt > $1.createdAt }.compactMap { pattern in
            let name = pattern.designer.trimmingCharacters(in: .whitespacesAndNewlines)
            return !name.isEmpty && seen.insert(name.lowercased()).inserted ? name : nil
        }
    }
}

extension GuideStep {
    fileprivate mutating func clearProgress() {
        isComplete = false
        rowsWorked = nil
        sectionCounterID = nil
        lastWorkedAt = nil
        castOn?.count = 0
    }
}

extension KnittingChart {
    fileprivate mutating func startAgain() {
        currentRow = 1
        currentStitch = 0
        repeatNumber = 1
        finished = false
    }
}

extension PatternGuide {
    /// Reads the pattern again without losing your place in sections that are still there.
    mutating func carryProgress(from old: PatternGuide) {
        func plain(_ text: String) -> String {
            text.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
        }
        var used = Set<UUID>()
        for i in steps.indices {
            let words = plain(steps[i].instruction)
            guard
                let match = old.steps.first(where: { step in
                    guard !used.contains(step.id), step.chartID == steps[i].chartID,
                        (step.castOn == nil) == (steps[i].castOn == nil)
                    else { return false }
                    let before = plain(step.instruction)
                    return before == words || (!words.isEmpty && !before.isEmpty && (before.contains(words) || words.contains(before)))
                })
            else { continue }
            used.insert(match.id)
            steps[i].id = match.id
            steps[i].isComplete = match.isComplete
            steps[i].rowsWorked = match.rowsWorked
            steps[i].sectionCounterID = match.sectionCounterID
            steps[i].lastWorkedAt = match.lastWorkedAt
            if let cast = match.castOn { steps[i].castOn = CastOn(count: cast.count, target: cast.target ?? steps[i].castOn?.target) }
        }
        activeStepID = old.active.flatMap { active in steps.contains { $0.id == active.id } ? active.id : nil }
    }
}

extension PatternPlan {
    /// A designer you have saved before, or a clear "by" line near the start of the pattern.
    static func designer(_ pages: [PatternPage], known: [String]) -> String {
        let text = pages.prefix(3).map(\.text).joined(separator: "\n") + "\n" + (pages.last?.text ?? "")
        let words = " " + text.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ") + " "
        for name in known {
            let key = name.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
            if key.count >= 3 && words.contains(" " + key + " ") { return name }
        }
        for line in (pages.first?.text ?? "").components(separatedBy: .newlines).prefix(40) {
            guard
                let g = WorkWording.groups(
                    #"^\s*(?:(?:a\s+)?(?:knitting\s+)?(?:pattern|design)\s+by|designed\s+by|design(?:er)?\s*:|by)\s*:?\s+([\p{L}][\p{L}'’&. -]{2,40}?)\s*$"#,
                    line)
            else { continue }
            let name = g[1].trimmingCharacters(in: .whitespaces)
            let parts = name.split(separator: " ")
            if parts.count <= 5, name.first?.isUppercase == true { return name == name.uppercased() ? name.capitalized : name }
        }
        return ""
    }
}

extension AppData {
    /// Yarns in the stash and yarns you have used before, newest first.
    var knownYarns: [YarnEntry] { YarnEntry.catalogue((yarnHistory ?? []) + (yarns ?? [])) }

    /// Keeps the details for next time. The amount, photo and place go with the stash entry.
    mutating func removeYarn(_ id: UUID) {
        guard let yarn = yarns?.first(where: { $0.id == id }) else { return }
        yarns?.removeAll { $0.id == id }
        var kept = yarn.colourCopy()
        kept.colourway = yarn.colourway
        var history = yarnHistory ?? []
        history.removeAll { $0.sameYarn(as: kept) && $0.colourway.lowercased() == kept.colourway.lowercased() }
        history.append(kept)
        yarnHistory = Array(history.suffix(300))
    }

    /// Earlier answers for one field, most recent first. The usual yarn weights follow your own.
    func yarnOptions(_ field: KeyPath<YarnEntry, String>, for draft: YarnEntry? = nil) -> [String] {
        var seen = Set<String>()
        let all = (yarnHistory ?? []) + (yarns ?? [])
        let source = draft.map { d in all.filter { $0.sameYarn(as: d) } } ?? all
        let usual =
            field == \YarnEntry.weight
            ? ["Lace", "Fingering", "Sport", "DK", "Worsted", "Aran", "Bulky", "Super bulky"] : []
        return (source.reversed().map { $0[keyPath: field] } + usual).compactMap {
            let value = $0.trimmingCharacters(in: .whitespacesAndNewlines)
            return !value.isEmpty && seen.insert(value.lowercased()).inserted ? value : nil
        }
    }
}

extension YarnEntry {
    func sameYarn(as other: YarnEntry) -> Bool {
        func key(_ y: YarnEntry) -> String {
            [y.brand, y.name].map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.joined(separator: "|")
        }
        return key(self) == key(other)
    }

    /// Known yarns that fit what has been typed so far.
    static func suggestions(for draft: YarnEntry, in known: [YarnEntry]) -> [YarnEntry] {
        let typed = "\(draft.brand) \(draft.name)".lowercased().split(separator: " ")
        guard !typed.isEmpty, typed.map(\.count).reduce(0, +) >= 2 else { return [] }
        return Array(
            known.filter { yarn in
                let label = "\(yarn.brand) \(yarn.name)".lowercased()
                return !yarn.sameYarn(as: draft) && typed.allSatisfy { label.contains($0) }
            }.prefix(4))
    }
}
