import Foundation

/// The yarn left on one occasion, and how much had been knitted by then.
struct YarnWeighing: Identifiable, Codable, Equatable {
    static let mostGrams = 100_000.0
    static let mostPerProject = 500

    var id = UUID()
    var date = Date()
    var grams: Double
    var counterID: UUID
    /// Rows finished on that counter, which is one less than the row being knitted.
    var rows: Int
    /// New yarn joined the pile since the weighing before, so the two cannot be compared.
    var addedYarn: Bool? = nil
    /// The counter was set back after this weighing, so later rows cannot be compared with it.
    var countReset: Bool? = nil

    var isValid: Bool {
        grams.isFinite && (0...Self.mostGrams).contains(grams) && (0...999_999).contains(rows)
            && date.timeIntervalSince1970.isFinite
    }

    /// Reads a weight to a hundredth of a gram.
    static func grams(from text: String, locale: Locale = .current) -> Double? {
        guard let value = amount(from: text, locale: locale), (0...mostGrams).contains(value) else { return nil }
        return (value * 100).rounded() / 100
    }

    /// Reads a decimal point or a decimal comma, and separators between thousands.
    static func amount(from text: String, locale: Locale = .current) -> Double? {
        var plain = ""
        for character in text.trimmingCharacters(in: .whitespacesAndNewlines) {
            if let digit = character.wholeNumberValue, (0...9).contains(digit), character.isNumber,
                character.unicodeScalars.first?.properties.numericType == .decimal
            {
                plain += String(digit)
            } else if [".", ","].contains(character) {
                plain.append(character)
            } else if character == "٫" {
                plain += "."
            } else if character == "٬" {
                plain += ","
            } else {
                return nil
            }
        }
        guard plain.contains(where: \.isNumber) else { return nil }
        let marks = plain.filter { !$0.isNumber }
        var decimal: Character?
        if Set(marks).count == 2 {
            decimal = marks.last
        } else if marks.count == 1 {
            // "1,234" is a thousand in English and a decimal in German. "0,125" is a decimal in both.
            let thousands = plain.range(of: #"^[1-9][0-9]{0,2}[.,][0-9]{3}$"#, options: .regularExpression) != nil
            if !(thousands && locale.groupingSeparator == marks) { decimal = marks.first }
        }
        let parts = decimal.map { plain.split(separator: $0, omittingEmptySubsequences: false).map(String.init) } ?? [plain]
        guard parts.count <= 2 else { return nil }
        var whole = parts[0]
        if whole.contains(where: { !$0.isNumber }) {
            guard whole.range(of: #"^[0-9]{1,3}(?:[.,][0-9]{3})+$"#, options: .regularExpression) != nil else { return nil }
            whole.removeAll { !$0.isNumber }
        }
        return Double((whole.isEmpty ? "0" : whole) + "." + (parts.count == 2 && !parts[1].isEmpty ? parts[1] : "0"))
    }

    static func number(_ grams: Double, places: Int = 2, grouping: Bool = true, locale: Locale = .current) -> String {
        let style = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...places)).locale(locale)
        return grams.formatted(grouping ? style : style.grouping(.never))
    }
}

/// How much yarn each row takes, worked out from weighings on one counter.
struct YarnRate: Equatable {
    /// Recent stretches of knitting to average, so earlier shaping matters less.
    static let recent = 3
    /// Kitchen scales often show whole grams. A smaller change is mostly rounding.
    static let minimumGrams = 3.0
    static let minimumRows = 2
    /// Kept to spare for shaping and changes in tension.
    static let shaping = 0.15
    /// How far off the change between two weighings may be on a scale showing whole grams.
    static let scaleError = 1.0

    var perRow: Double
    /// The part of an estimate to keep to spare. Larger when little yarn has been weighed off.
    var margin: Double

    init?(_ weighings: [YarnWeighing], counterID: UUID) {
        var grams = 0.0
        var rows = 0
        var stretches = 0
        for (before, after) in zip(weighings, weighings.dropFirst()).reversed()
        where before.counterID == counterID && Self.comparable(before, after) {
            grams += before.grams - after.grams
            rows += after.rows - before.rows
            stretches += 1
            if stretches >= Self.recent, grams >= Self.minimumGrams, rows >= Self.minimumRows { break }
        }
        guard grams >= Self.minimumGrams, rows >= Self.minimumRows else { return nil }
        perRow = grams / Double(rows)
        margin = Self.shaping + Self.scaleError / grams
    }

    /// Yarn went into new rows, and nothing else changed the pile or the count.
    static func comparable(_ before: YarnWeighing, _ after: YarnWeighing) -> Bool {
        before.counterID == after.counterID && after.rows > before.rows && after.grams <= before.grams
            && after.addedYarn != true && before.countReset != true
    }
}

struct YarnEstimate: Equatable {
    enum Verdict { case enough, close, short }
    enum Finish: Equatable { case goal, section, guide }

    var rate: YarnRate
    var finish: Finish
    var countsRows: Bool
    /// Yarn left now, allowing for rows knitted since the last weighing.
    var have: Double
    var need: Double
    var spare: Double

    var verdict: Verdict {
        // Less than half a gram either way is too close to call a shortfall.
        have - need < -0.5 ? .short : have - need >= spare ? .enough : .close
    }
    // Rounded so that neither number looks better than it is. The nudge hides floating-point dust.
    private var needShown: Double { max(1, (need - 0.05).rounded(.up)) }
    private var haveShown: Double { (have + 0.05).rounded(.down) }

    var headline: String {
        switch verdict {
        case .enough: return "Looks like enough"
        case .close: return "It’s close"
        case .short: return "Probably not enough"
        }
    }
    func message(locale: Locale = .current) -> String {
        func g(_ value: Double) -> String { YarnWeighing.number(value, places: 0, locale: locale) + " g" }
        let end: String
        switch finish {
        case .goal: end = "to reach your goal"
        case .section: end = "to finish this section"
        case .guide: end = "to finish the guide"
        }
        let sum = "You’ll use about \(g(needShown)) more \(end) and have about \(g(haveShown)) left."
        switch verdict {
        case .enough: return sum
        case .close: return sum + " That’s cutting it fine. Weigh again in a few rows."
        case .short: return sum + " You may run about \(g(needShown - haveShown)) short."
        }
    }
    func spareText(locale: Locale = .current) -> String {
        let grams = YarnWeighing.number(max(1, (spare - 0.05).rounded(.up)), places: 0, locale: locale)
        return "It’s an estimate. “Looks like enough” means at least \(grams) g to spare here, "
            + "because shaped rows use different amounts and scales round."
    }
}

/// What can be said about a project's yarn today, or what is missing.
enum YarnAnswer: Equatable {
    case finished
    case noWeighings
    case counterDeleted
    case movedOn(counter: String)
    case countWentBack
    case nothingLeftToKnit
    case oneWeighing
    case firstOnCounter
    case startedAgain
    case noNewRows
    case tooSmall
    case weighAgain
    case noGoal(rate: YarnRate, rows: Int, countsRows: Bool)
    case estimate(YarnEstimate)

    var headline: String {
        switch self {
        case .finished: return "This project is finished"
        case .noWeighings: return "Weigh your yarn twice to find out"
        case .nothingLeftToKnit: return "You’ve knitted all the rows you set"
        case .oneWeighing, .firstOnCounter, .startedAgain, .noNewRows, .tooSmall:
            return "Knit a few rows, then weigh again"
        case .counterDeleted, .movedOn, .countWentBack, .weighAgain: return "Time to weigh again"
        case .noGoal: return "Add a goal to find out"
        case .estimate(let estimate): return estimate.headline
        }
    }

    func message(locale: Locale = .current) -> String {
        switch self {
        case .finished: return "Move it to In Progress if you’d like to weigh more yarn."
        case .noWeighings:
            return "Weigh what’s left, knit a few rows and weigh it again. "
                + "You’ll see how much each row uses and whether you have enough to finish."
        case .nothingLeftToKnit: return "If there’s more to knit, raise the goal or choose the next section."
        case .oneWeighing: return "Your first weighing is saved. The second one shows how much yarn your rows use."
        case .firstOnCounter: return "This is the first weighing on this counter, so there’s nothing to compare it with yet."
        case .startedAgain: return "Your last weighing is a fresh start. One more will show how much yarn your rows use."
        case .noNewRows: return "No rows were added between your last two weighings."
        case .tooSmall: return "The weight has hardly changed, so it’s too soon to tell."
        case .counterDeleted: return "The counter you used last time has been deleted."
        case .movedOn(let counter): return "You’ve moved on to \(counter). Weigh what’s left to start from here."
        case .countWentBack: return "Your count is lower than when you last weighed."
        case .weighAgain: return "You’ve knitted a lot since your last weighing. At that rate, the yarn would be used up by now."
        case .noGoal(_, let rows, let countsRows):
            let unit = countsRows ? "row" : "count"
            let amount =
                rows == 0
                ? "less than one more \(unit)"
                : "about \(rows.formatted(.number.locale(locale))) more \(unit)\(rows == 1 ? "" : "s")"
            return "With some kept to spare, what’s left is enough for \(amount)."
        case .estimate(let estimate): return estimate.message(locale: locale)
        }
    }

    /// How much each row uses, once it is known.
    func rateText(locale: Locale = .current) -> String? {
        let rate: YarnRate
        let countsRows: Bool
        switch self {
        case .noGoal(let known, _, let rows): (rate, countsRows) = (known, rows)
        case .estimate(let estimate): (rate, countsRows) = (estimate.rate, estimate.countsRows)
        default: return nil
        }
        let unit = countsRows ? "a row" : "a count"
        if rate.perRow < 0.01 { return "Less than \(YarnWeighing.number(0.01, locale: locale)) g \(unit)" }
        let places = rate.perRow < 1 ? 2 : rate.perRow < 10 ? 1 : 0
        return "About \(YarnWeighing.number(rate.perRow, places: places, locale: locale)) g \(unit)"
    }
}

extension KnittingProject {
    /// The guide section that decides this counter's rows, when the counter shows the current row.
    private func section(for counterID: UUID) -> GuideStep? {
        guard linkRowsToGuide != false else { return nil }
        if let step = pattern?.active, dedicatedCounter(for: step)?.id == counterID { return step }
        return pattern?.steps.last { $0.castOn == nil && $0.sectionCounterID == counterID }
    }

    func countsRows(_ counterID: UUID) -> Bool {
        guard let index = counters.firstIndex(where: { $0.id == counterID }) else { return true }
        return counters[index].countsTowardStatistics ?? (index == 0) || section(for: counterID) != nil
    }

    /// Rows completed. A section's own counter shows the row being knitted, so it is one ahead.
    func rowsFinished(on counterID: UUID) -> Int? {
        guard let counter = counters.first(where: { $0.id == counterID }) else { return nil }
        guard let step = section(for: counterID) else { return counter.value }
        return step.rowsWorked ?? 0
    }

    /// Rows still to knit: to the counter's goal, or else through the guide as far as its targets are known.
    func rowsLeft(on counterID: UUID) -> (rows: Int, finish: YarnEstimate.Finish)? {
        guard let counter = counters.first(where: { $0.id == counterID }),
            let done = rowsFinished(on: counterID)
        else { return nil }
        if let goal = counter.goal { return (max(0, goal - done), .goal) }
        guard linkRowsToGuide != false, guideCounter?.id == counterID, let active = pattern?.active else { return nil }
        func left(_ step: GuideStep) -> Int? {
            step.isComplete ? 0 : step.target(in: charts ?? []).map { max(0, $0 - (step.rowsWorked ?? 0)) }
        }
        // A shared counter runs through the whole guide. A section's own counter covers that section.
        if section(for: counterID) == nil {
            let steps = (pattern?.steps ?? []).filter { $0.castOn == nil }.map(left)
            if !steps.contains(nil) { return (steps.reduce(0) { $0 + ($1 ?? 0) }, .guide) }
        }
        return left(active).map { ($0, .section) }
    }

    /// The counter to offer for the next weighing.
    var weighingCounter: RowCounter? {
        if linkRowsToGuide != false, let counter = guideCounter { return counter }
        return counters.first { $0.id == weighings?.last?.counterID } ?? rowCounter ?? counters.first
    }

    /// Weighings are kept in the order they were added.
    var yarnAnswer: YarnAnswer {
        if review?.completedAt != nil { return .finished }
        let all = weighings ?? []
        guard let last = all.last else { return .noWeighings }
        guard let now = rowsFinished(on: last.counterID) else { return .counterDeleted }
        if linkRowsToGuide != false, let current = guideCounter, current.id != last.counterID,
            section(for: last.counterID) != nil
        {
            return .movedOn(counter: current.name)
        }
        guard last.countReset != true, now >= last.rows else { return .countWentBack }
        let left = rowsLeft(on: last.counterID)
        if left?.rows == 0 { return .nothingLeftToKnit }
        guard let rate = YarnRate(all, counterID: last.counterID) else {
            guard let before = all.dropLast().last else { return .oneWeighing }
            if YarnRate.comparable(before, last) { return .tooSmall }
            if before.counterID != last.counterID { return .firstOnCounter }
            if last.addedYarn != true, before.countReset != true, before.rows == last.rows { return .noNewRows }
            return .startedAgain
        }
        let have = last.grams - Double(now - last.rows) * rate.perRow
        guard have > 0 || now == last.rows else { return .weighAgain }
        let rowsKnown = countsRows(last.counterID)
        guard let left else {
            let covered = last.grams / (rate.perRow * (1 + rate.margin)) - Double(now - last.rows)
            return .noGoal(rate: rate, rows: Int(min(999_999, max(0, covered))), countsRows: rowsKnown)
        }
        let need = Double(left.rows) * rate.perRow
        // Rows since the weighing are estimated too, so they carry the same margin.
        let spare = (need + last.grams - have) * rate.margin
        return .estimate(
            YarnEstimate(
                rate: rate, finish: left.finish, countsRows: rowsKnown, have: have, need: need, spare: spare))
    }

    mutating func saveWeighing(_ weighing: YarnWeighing) {
        var saved = weighing
        guard let index = weighings?.firstIndex(where: { $0.id == weighing.id }) else {
            weighings = (weighings ?? []) + [saved]
            return
        }
        // Correcting the count answers the question the reset raised.
        if let old = weighings?[index], old.rows != saved.rows || old.counterID != saved.counterID {
            saved.countReset = nil
        }
        weighings?[index] = saved
    }

    /// The weighings on either side become neighbours, so they inherit why they cannot be compared.
    mutating func removeWeighing(_ id: UUID) {
        guard var all = weighings, let index = all.firstIndex(where: { $0.id == id }) else { return }
        let removed = all.remove(at: index)
        if removed.addedYarn == true, all.indices.contains(index) { all[index].addedYarn = true }
        if removed.countReset == true, index > 0 { all[index - 1].countReset = true }
        weighings = all.isEmpty ? nil : all
    }

    func validateWeighings() throws {
        let all = weighings ?? []
        guard all.count <= YarnWeighing.mostPerProject else {
            throw PurlError.message(
                "A project can keep \(YarnWeighing.mostPerProject) weighings. Delete an older one first.")
        }
        guard all.allSatisfy(\.isValid), Set(all.map(\.id)).count == all.count else {
            throw PurlError.message("Check the yarn weighings.")
        }
    }
}

extension AppData {
    /// Taking rows back one at a time is ordinary undoing. A bigger drop means the counter was set back, perhaps
    /// for a second sleeve, and its rows no longer follow on from the last weighing.
    mutating func noteCountResets(previous: AppData) {
        for i in projects.indices {
            guard let saved = projects[i].weighings, let last = saved.last, last.countReset != true,
                let old = previous.projects.first(where: { $0.id == projects[i].id }), old.weighings?.last == last,
                let before = old.rowsFinished(on: last.counterID),
                let after = projects[i].rowsFinished(on: last.counterID),
                before - after > 1, after == 0 || after < last.rows
            else { continue }
            projects[i].weighings?[saved.count - 1].countReset = true
        }
    }
}

extension AppData {
    /// Yarns kept for a project whose weight can be set. Without grams per skein there is nothing to divide by.
    func stashYarns(for projectID: UUID) -> [YarnEntry] {
        (yarns ?? []).filter { $0.projectID == projectID && $0.gramsPerSkein > 0 }
    }

    /// The last weighing and the linked yarns that say something else.
    func stashUpdates(for projectID: UUID) -> (grams: Double, yarns: [YarnEntry])? {
        guard let last = projects.first(where: { $0.id == projectID })?.weighings?.last else { return nil }
        let linked = stashYarns(for: projectID)
        // One of several yarns already matching means the weighing was of that one.
        guard !linked.contains(where: { abs($0.gramsRemaining - last.grams) < 0.05 }), !linked.isEmpty else { return nil }
        return (last.grams, linked)
    }

    mutating func setStash(_ yarnID: UUID, grams: Double) throws {
        guard let i = yarns?.firstIndex(where: { $0.id == yarnID }), grams.isFinite, grams >= 0,
            let perSkein = yarns?[i].gramsPerSkein, perSkein > 0
        else { throw PurlError.message("Add grams per skein to this yarn in your stash first.") }
        yarns?[i].stockGrams = grams
    }
}
