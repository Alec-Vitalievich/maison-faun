import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

extension SavedPattern {
    /// The checked sections and charts are ready, so a new project can start without another scan.
    var isReady: Bool { !(guide?.steps ?? []).isEmpty }

    /// Keeps a checked guide with the pattern, without anyone's progress in it.
    mutating func keep(_ source: PatternGuide, charts used: [KnittingChart]) {
        guard isPDF, source.filename == filename else { return }
        var guide = source
        guide.pageInk = nil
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
        guide.pageInk = nil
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
        checkpoint = nil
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
    /// The sections were read by an earlier version of the app.
    var isDated: Bool { (builderVersion ?? 0) < GuideBuilder.version && !pages.isEmpty }

    /// The same pattern read again by this version. Your place is kept, and the earlier steps can be restored.
    func rebuilt(charts: [KnittingChart]) -> PatternGuide {
        let linked = Set(steps.compactMap(\.chartID))
        // A chart you drew yourself and never linked is not part of the pattern.
        let draft = PatternPlan.make(pages: pages, charts: charts.filter { $0.sourcePage != nil || linked.contains($0.id) })
        var new = self
        new.previousSteps = steps
        new.steps = draft.steps
        new.referenceText = draft.reference
        new.warnings = draft.warnings
        new.resize(from: nil)
        new.carryProgress(from: self)
        new.builderVersion = GuideBuilder.version
        new.reviewed = false
        return new
    }

    /// The sections from before the last rebuild, with the knitting done since then.
    func restoringPrevious() -> PatternGuide? {
        guard var earlier = previousSteps else { return nil }
        let known = Set(earlier.map(\.id))
        var active: UUID?
        for i in earlier.indices {
            guard let now = steps.firstIndex(where: { $0.id == earlier[i].id }) else { continue }
            // One earlier section may be several now. It is done when all of them are.
            let parts = [steps[now]] + steps[(now + 1)...].prefix { !known.contains($0.id) }
            if parts.contains(where: { $0.id == self.active?.id }) { active = earlier[i].id }
            earlier[i].isComplete = earlier[i].isComplete || parts.allSatisfy(\.isComplete)
            earlier[i].rowsWorked = steps[now].rowsWorked
            earlier[i].checkpoint = steps[now].checkpoint
            earlier[i].sectionCounterID = steps[now].sectionCounterID
            earlier[i].lastWorkedAt = parts.compactMap(\.lastWorkedAt).max()
            if let count = steps[now].castOn?.count { earlier[i].castOn?.count = count }
        }
        var new = self
        new.steps = earlier
        new.previousSteps = nil
        new.reviewed = false
        new.resize(from: nil)
        new.activeStepID = active
        return new
    }

    /// Better sections for a guide saved by an earlier version. Nil when nothing would change or the knitting is done.
    func improved(charts: [KnittingChart]) -> PatternGuide? {
        guard isDated, !steps.allSatisfy(\.isComplete) else { return nil }
        let new = rebuilt(charts: charts)
        func outline(_ steps: [GuideStep]) -> [GuideStep] {
            steps.map {
                var step = GuideStep(
                    title: $0.title, instruction: $0.instruction, pageNumber: 1, chartID: $0.chartID,
                    chartPasses: $0.chartPasses, rowGoal: $0.rowGoal, rowRepeat: $0.rowRepeat, openEnded: $0.openEnded)
                step.id = sameID
                return step
            }
        }
        return new.steps.isEmpty || outline(new.steps) == outline(steps) ? nil : new
    }
    private var sameID: UUID { UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)) }

    /// Reads the pattern again without losing your place in sections that are still there.
    mutating func carryProgress(from old: PatternGuide) {
        func plain(_ text: String) -> String {
            text.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
        }
        var used = Set<UUID>()
        var matches: [Int: GuideStep] = [:]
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
            matches[i] = match
        }
        // The wording around a chart may be split differently now. The chart itself is still the same knitting.
        for chart in Set(steps.compactMap(\.chartID)) {
            let new = steps.indices.filter { matches[$0] == nil && steps[$0].chartID == chart }
            let before = old.steps.filter { !used.contains($0.id) && $0.chartID == chart }
            guard new.count == before.count else { continue }
            for (i, match) in zip(new, before) { matches[i] = match }
        }
        for (i, match) in matches {
            steps[i].id = match.id
            steps[i].isComplete = match.isComplete
            steps[i].rowsWorked = match.rowsWorked
            steps[i].checkpoint = match.checkpoint
            steps[i].sectionCounterID = match.sectionCounterID
            steps[i].lastWorkedAt = match.lastWorkedAt
            if let cast = match.castOn { steps[i].castOn = CastOn(count: cast.count, target: cast.target ?? steps[i].castOn?.target) }
        }
        // Sections that are new to the guide, but not to your knitting.
        // A cast-on or a chart kept its other wording out of the way, so ribbing found there may have been missed.
        let finished = old.steps.allSatisfy(\.isComplete)
        let done = old.steps.filter { $0.isComplete && $0.castOn == nil && $0.chartID == nil }.map { plain($0.instruction) }
        for i in steps.indices where matches[i] == nil && steps[i].castOn == nil {
            let words = plain(steps[i].instruction)
            if finished || !words.isEmpty && done.contains(where: { $0.contains(words) }) {
                steps[i].isComplete = true
            }
        }
        activeStepID = nil
        guard let active = old.active, var i = steps.firstIndex(where: { $0.id == active.id }) else { return }
        if (active.rowsWorked ?? 0) > 0 || active.isComplete {
            for k in 0..<i where matches[k] == nil { steps[k].isComplete = true }
        } else {
            // You haven't started this section, so begin with any new one found just before it, such as missed ribbing.
            while i > 0, matches[i - 1] == nil, !steps[i - 1].isComplete { i -= 1 }
        }
        activeStepID = steps[i].id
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

/// Points are fractions of the visible crop box. The source PDF is never modified.
struct PatternStroke: Codable {
    var tool: Int
    var points: [CGPoint]

    // Avoid relying on platform-specific CGPoint Codable conformances.
    private struct Coordinate: Codable {
        let x: Double
        let y: Double
    }
    private enum CodingKeys: String, CodingKey { case tool, points }

    init(tool: Int, points: [CGPoint]) {
        self.tool = tool
        self.points = points
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        tool = try container.decode(Int.self, forKey: .tool)
        let coordinates = try container.decode([Coordinate].self, forKey: .points)
        guard (0...2).contains(tool), coordinates.allSatisfy({ (0...1).contains($0.x) && (0...1).contains($0.y) }) else {
            throw DecodingError.dataCorruptedError(forKey: .points, in: container, debugDescription: "Invalid page marks")
        }
        points = coordinates.map { CGPoint(x: CGFloat($0.x), y: CGFloat($0.y)) }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(tool, forKey: .tool)
        try container.encode(points.map { Coordinate(x: Double($0.x), y: Double($0.y)) }, forKey: .points)
    }
    var line: [CGPoint] {
        if tool == 1, let first = points.first, let last = points.last { return [first, last] }
        return points
    }
    static func pagePoint(_ p: CGPoint, rotation: Int, size: CGSize) -> CGPoint {
        let xy: (CGFloat, CGFloat)
        switch rotation {
        case 90: xy = (p.y, p.x)
        case 180: xy = (1 - p.x, p.y)
        case 270: xy = (1 - p.y, 1 - p.x)
        default: xy = (p.x, 1 - p.y)
        }
        return CGPoint(x: xy.0 * size.width, y: xy.1 * size.height)
    }
}
