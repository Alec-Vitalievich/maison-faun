import Foundation

/// Your own tension, measured over 10 cm.
struct KnittingGauge: Codable, Equatable {
    var stitches: Double
    var rows: Double? = nil

    static let range = 1.0...200.0
    var isValid: Bool { Self.range.contains(stitches) && (rows.map(Self.range.contains) ?? true) }

    /// The nearest number of stitches for a width that fits a stitch pattern, such as a multiple of 8 plus 2.
    func castOn(centimetres: Double, multiple: Int = 1, plus: Int = 0) -> Int? {
        let multiple = max(1, multiple), plus = max(0, plus)
        let exact = centimetres * stitches / 10
        guard centimetres > 0, exact.isFinite, exact <= 9_999, multiple <= 999, plus <= 999 else { return nil }
        let repeats = max(1, ((exact - Double(plus)) / Double(multiple)).rounded())
        return Int(repeats) * multiple + plus
    }
    func centimetres(stitches count: Int) -> Double { Double(count) * 10 / stitches }

    func rowCount(centimetres: Double) -> Int? {
        guard let rows, centimetres > 0, centimetres * rows / 10 <= 99_999 else { return nil }
        return max(1, Int((centimetres * rows / 10).rounded()))
    }

    /// The tension a pattern asks for, when it gives exactly one over 10 cm or 4 inches.
    static func printed(in text: String) -> KnittingGauge? {
        var found: [KnittingGauge] = []
        let number = #"(?<![\d.,/])(\d{1,2}(?:[.,]\d{1,2})?)\s*"#
        let lines = text.components(separatedBy: .newlines)
        for (index, line) in lines.enumerated() {
            guard WorkWording.isGauge(line),
                WorkWording.has(#"(?<![\d.,])(?:10\s*(?:cm)?\s*(?:[x×]|by)\s*10|10\s*cm|10\s*centimet|4\s*(?:in\b|inch|["”″]))"#, line),
                let sts = WorkWording.groups(number + #"(?:sts?|stitches)\b"#, line).flatMap({ YarnWeighing.amount(from: $0[1]) }),
                Self.range.contains(sts)
            else { continue }
            // The rows are often printed on the next line.
            let near = [line, index + 1 < lines.count ? lines[index + 1] : ""]
            let rows = near.lazy.compactMap {
                WorkWording.groups(number + #"(?:rows|rounds|rnds)\b"#, $0).flatMap { YarnWeighing.amount(from: $0[1]) }
            }.first
            let gauge = KnittingGauge(stitches: sts, rows: rows.flatMap { Self.range.contains($0) ? $0 : nil })
            if !found.contains(gauge) { found.append(gauge) }
        }
        return found.count == 1 ? found[0] : nil
    }

    /// "20 cm" or "8 inches". Nil while several sizes are still listed.
    static func centimetres(in length: String) -> Double? {
        guard let g = WorkWording.groups(#"^\s*(\d{1,3}(?:[.,]\d{1,2})?)?\s?([½¼¾⅓⅔⅛⅜⅝⅞])?\s*(cm|centimet\w+|in(?:ch(?:es)?)?|["”″])\s*$"#, length)
        else { return nil }
        let fractions = ["½": 0.5, "¼": 0.25, "¾": 0.75, "⅓": 1.0 / 3, "⅔": 2.0 / 3, "⅛": 0.125, "⅜": 0.375, "⅝": 0.625, "⅞": 0.875]
        let value = (YarnWeighing.amount(from: g[1]) ?? 0) + (fractions[g[2]] ?? 0)
        guard value > 0 else { return nil }
        return g[3].lowercased().hasPrefix("c") ? value : value * 2.54
    }
}

/// Increases or decreases spread across one row.
struct EvenShaping: Equatable {
    /// Knit this many, then shape once, and do that this many times.
    struct Part: Equatable {
        var knit: Int
        var times: Int
    }
    var parts: [Part]
    /// Plain stitches after the last increase or decrease.
    var end: Int
    var increasing: Bool

    /// Nil when nothing changes, or when it can't be done in one row.
    init?(from start: Int, to finish: Int, inTheRound: Bool) {
        let count = abs(finish - start)
        guard (1...9_999).contains(start), (1...9_999).contains(finish), count > 0 else { return nil }
        increasing = finish > start
        // A made stitch sits between two others. A decrease uses up two stitches.
        let plain = increasing ? start : start - 2 * count
        guard plain >= 0, !increasing || count <= (inTheRound ? start : start - 1) else { return nil }
        let short = plain / count
        var longer = plain % count
        var shorter = count - longer
        if inTheRound {
            parts = [Part(knit: short + 1, times: longer), Part(knit: short, times: shorter)].filter { $0.times > 0 }
            end = 0
            return
        }
        // Half of one stretch goes at each edge, so the shaping stays clear of the seams.
        let split: Int
        if increasing && short == 1 {
            split = 2
            longer -= 1
        } else {
            split = short
            shorter -= 1
        }
        end = split / 2
        parts = [Part(knit: split - end, times: 1)]
        for next in [Part(knit: short + 1, times: longer), Part(knit: short, times: shorter)] where next.times > 0 {
            if parts[parts.count - 1].knit == next.knit {
                parts[parts.count - 1].times += next.times
            } else {
                parts.append(next)
            }
        }
    }

    var text: String {
        let stitch = increasing ? "M1" : "K2tog"
        var pieces = parts.map { part -> String in
            let once = part.knit > 0 ? "K\(part.knit), \(stitch)" : stitch
            return part.times == 1 ? once : "(\(once)) \(part.times) times"
        }
        if end > 0 { pieces.append("K\(end)") }
        return pieces.joined(separator: ", ")
    }
}

extension KnittingProject {
    /// About how many rows a section measured by length will take at your tension.
    var rowsForLength: Int? {
        guard let gauge, let step = pattern?.active, step.castOn == nil, step.target(in: charts ?? []) == nil else { return nil }
        let text = pattern?.wording(step.instruction) ?? step.instruction
        return WorkWording.lengthGoal(text).flatMap(KnittingGauge.centimetres(in:)).flatMap(gauge.rowCount(centimetres:))
    }
}
