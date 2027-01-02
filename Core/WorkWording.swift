import Foundation

/// The rows of a written section that are worked again. The row goal holds how far the repeats go.
struct RowRepeat: Codable, Equatable {
    var first: Int
    var last: Int
    var length: Int { last - first + 1 }

    /// The printed row to follow when counting straight through every repeat.
    func patternRow(_ row: Int) -> Int { row <= last ? max(1, row) : first + (row - first) % length }
    func goal(passes: Int) -> Int { last + length * (max(1, passes) - 1) }
    func passes(goal: Int) -> Int { goal <= last ? 1 : 1 + (goal - last + length - 1) / length }
    func completed(_ rowsWorked: Int) -> Int { rowsWorked < last ? 0 : 1 + (rowsWorked - last) / length }
}

/// Reads fabrics, lengths and repeat counts out of a pattern's own wording.
enum WorkWording {
    static func groups(_ pattern: String, _ line: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
            let m = re.firstMatch(in: line, range: NSRange(line.startIndex..., in: line))
        else { return nil }
        return (0..<m.numberOfRanges).map { n in
            guard let r = Range(m.range(at: n), in: line) else { return "" }
            return String(line[r])
        }
    }
    static func has(_ pattern: String, _ line: String) -> Bool { groups(pattern, line) != nil }

    private static let list = #"(?:\s*[\[(][^\])]{1,60}[\])](?:\s*\d{1,3})?)*"#
    // A needle's own length, such as "60 cm circular needle", is not a length to knit.
    private static let measure =
        #"(?<![\d.,/])(\d{1,3}(?:[.,]\d{1,2})?(?:\s?[½¼¾⅓⅔⅛⅜⅝⅞])?"# + list
        + #"\s*(?:cm\b|centimet(?:re|er)s?\b|inch(?:es)?\b|in\b(?=\s*(?:[.,;)/]|$|from\b|long\b|or\b))|["”″]))"#
        + #"(?!\s*(?:long\s+)?(?:circular|needles?|cable|cord|tips?|dpns?)\b)"#

    static func fabric(_ line: String) -> String? {
        if has(#"\brib(?:bing|bed)?\b"#, line) {
            let ratio =
                groups(#"(?<!\d)(\d{1,2})\s*[x×/]\s*(\d{1,2})(?!\d)"#, line)
                ?? groups(#"\bk(?:nit)?\s*(\d{1,2})\s*,?\s*(?:and\s+)?p(?:url)?\s*(\d{1,2})\b"#, line)
            return ratio.map { "\($0[1])×\($0[2]) ribbing" } ?? "Ribbing"
        }
        if has(#"\b(?:stockinette|stocking[ -]st(?:itch)?|st\.? st)\b"#, line) { return "Stockinette stitch" }
        if has(#"\bgarter\b"#, line) { return "Garter stitch" }
        if has(#"\bmoss st(?:itch)?\b"#, line) { return "Moss stitch" }
        if has(#"\bseed st(?:itch)?\b"#, line) { return "Seed stitch" }
        if let g = groups(#"^\s*\*?\s*k\s*(\d{1,2})\s*,?\s*p\s*(\d{1,2})\b"#, line), length(line) != nil {
            return "K\(g[1]), P\(g[2])"
        }
        return nil
    }

    /// "20 cm", with any size alternatives still in place.
    static func length(_ line: String) -> String? {
        // "3.5 mm circular needle (40 cm)" gives the needle's length.
        let work = line.replacingOccurrences(
            of: #"\bneedles?\b[^.()]{0,12}\([^)]*\)"#, with: "needle", options: [.regularExpression, .caseInsensitive])
        return groups(measure, work)?[1].replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    }

    /// How far to knit when the pattern gives a length instead of a row count.
    static func lengthGoal(_ text: String) -> String? {
        // "approx. 20 cm" is still one sentence.
        let sentences = text.replacingOccurrences(
            of: #"(?i)(?<!\bapprox)(?<!\bca)(?<!\bst)(?<!\bsts)[.!?]\s+"#, with: "\n", options: .regularExpression)
        for line in sentences.components(separatedBy: "\n") where !isGauge(line) && !isMeasurement(line) {
            guard let value = length(line) else { continue }
            if fabric(line) != nil || has(#"\b(?:until|for|to|measur\w+)\b.*\d"#, line) { return value }
        }
        return nil
    }

    static func rowCount(_ line: String) -> Int? {
        guard !has(#"\b(?:every|each)\s+(?:\w+\s+)?\d*\s*(?:rows?|rounds?|rnds?)\b"#, line),
            let g = groups(#"(?<![\d(),/–-])\b(\d{1,4})\s+(?:(?:more|plain)\s+)?(?:rows?|rounds?|rnds?)\b"#, line),
            let n = Int(g[1]), n > 0
        else { return nil }
        return n
    }

    static func isGauge(_ line: String) -> Bool {
        has(
            #"^\s*=|\b(?:sts?|stitches|rows|rounds|rnds)\b[^=(]*=[^=]{0,12}(?:cm\b|in\b|inch|["”″])|(?:cm|in|inch(?:es)?|["”″])\s*=\s*\d+\s*(?:sts?|stitches)\b|\b(?:gauge|tension|swatch)\b|\bst(?:itche)?s?\.?\s*(?:x|×|and|&|/)\s*\d+\s*(?:rows|rounds|rnds)|\b10\s*(?:cm)?\s*(?:x|×|by)\s*10\b"#,
            line)
    }

    /// A finished size, such as "Length: 44 cm (from the stockinette transition)".
    static func isMeasurement(_ line: String) -> Bool {
        has(#"^\s*(?:(?:finished|total|body|sleeve)\s+)?(?:width|length|height|circumference|chest|bust|measurements?)\b[^:]{0,30}:(?!.*\b(?:work|knit|until)\b)"#, line)
    }

    /// A stage of its own, such as "2x2 ribbing for 20 cm", whichever word it starts with.
    static func isFabricWork(_ line: String) -> Bool {
        fabric(line) != nil && !isGauge(line) && !isMeasurement(line)
            && (length(line) != nil || rowCount(line) != nil || has(#"\buntil\b"#, line)
                || has(#"\b(?:rows|rounds|rnds)\b"#, line) && has(#"\d\s*[(\[]\s*\d"#, line))
    }

    // MARK: Repeats

    private static let words = [
        "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "thirteen",
        "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen", "twenty",
    ]
    private static let number = #"(?:(?<![\d.,(])\d{1,3}|"# + words.joined(separator: "|") + ")"
    // "2 x 2" is a rib, not a repeat, so an x may not sit between two numbers.
    private static let phrase =
        "(?:" + number + #"\s*(?:more\s+|additional\s+|further\s+|extra\s+)?(?:times|(?:vertical\s+)?repeats|[x×](?!\s*\d)(?=\W|$))"#
        + #"|(?<![\w])(?<!\d\s)[x×]\s*\d{1,3}(?!\s*(?:\d|sts?\b|cm\b|stitches\b|rows?\b|rounds?\b))|\bonce|\btwice|\bthrice)"#

    private static func value(_ phrase: String) -> Int {
        let s = phrase.lowercased()
        if let digits = groups(#"\d{1,3}"#, s)?[0], let n = Int(digits) { return min(999, max(1, n)) }
        if s.hasPrefix("once") { return 1 }
        if s.hasPrefix("twice") { return 2 }
        if s.hasPrefix("thrice") { return 3 }
        let word = groups(#"^[a-z]+"#, s)?[0] ?? ""
        return (words.firstIndex(of: word) ?? 0) + 1
    }

    /// The number of times to work the section from bottom to top, or nil when the wording gives none.
    /// Repeats across a row are left out: they do not add rows.
    static func repeats(_ text: String) -> Int? {
        let vertical = #"(?:vertically|in height|high|in the vertical direction)"#
        if let g = groups("(" + phrase + #")\s+"# + vertical + #"\b"#, text)
            ?? groups(#"\b"# + vertical + #"\s+("# + phrase + ")", text)
        {
            return value(g[1])
        }
        let sentences = text.components(separatedBy: CharacterSet(charactersIn: ".!?;\n"))
        var before = ""
        var found: (count: Int, clear: Bool)?
        for line in sentences {
            defer { before += line + "\n" }
            if has(#"\b(?:across|around|horizontal(?:ly)?|in width|wide|(?:each|every|per) (?:row|round|rnd)|to end)\b|\*"#, line) {
                continue
            }
            if let g = groups(#"\b(?:total(?: of)?|altogether)\s*:?\s*("# + phrase + ")", line)
                ?? groups("(" + phrase + #")\s*(?:in total|total|altogether)\b"#, line)
            {
                return value(g[1])
            }
            guard let g = groups("^(.*?)(" + phrase + #")(\s+(?:more|again))?"#, line) else { continue }
            var count = value(g[2])
            let clear = has(#"\b(?:charts?|diagrams?|motif|pattern|rows?|rounds?|rnds?|rep(?:eat)?)\b"#, line)
            let more = !g[3].isEmpty || has(#"\b(?:more|additional|further|extra)\b"#, g[2])
            let worked = #"\b(?:work|follow|knit|once|(?:rows?|rounds?|rnds?)\.?\s*\d)"#
            if more && has(worked, before) { count += 1 }
            // "Work it once, then repeat 8 more times."
            if let rest = Range(NSRange(location: (g[0] as NSString).length, length: (line as NSString).length - (g[0] as NSString).length), in: line),
                !more, let next = groups("(" + phrase + #")(\s+(?:more|again))?"#, String(line[rest])),
                !next[2].isEmpty || has(#"\b(?:more|additional|further|extra)\b"#, next[1])
            {
                count += value(next[1])
            }
            if found == nil || (clear && !(found?.clear ?? false)) || (more && has(worked, before)) {
                found = (min(999, count), clear)
            }
        }
        return found?.count
    }

    /// "9 (10, 11) times", which needs a size before it can be counted.
    static func sizedRepeats(_ text: String) -> String? {
        groups(#"\b\d{1,3}\s*[(\[][\d\s,;:/–-]+[)\]](?:\s*\d{1,3})?\s*(?:times|repeats|[x×])(?=\W|$)"#, text)?[0]
    }

    private static let plainRow = #"\b(?:work|knit|purl)(?:\s+for)?\s+(\d{1,4})\s+(?:plain )?(?:rows?|rnds?|rounds?)\b"#
    /// "Repeat these 2 rows", but not "repeat from *".
    private static let repeatedRows = #"\b(?:repeat|rep)\b[^.;\n*]{0,24}\b(?:rows?|rounds?|rnds?)\b"#

    private static func plainRows(_ text: String) -> [Int] {
        guard let re = try? NSRegularExpression(pattern: plainRow, options: .caseInsensitive) else { return [] }
        return re.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap {
            Range($0.range(at: 1), in: text).flatMap { Int(text[$0]) }
        }
    }

    /// "Knit 1 row, purl 1 row, repeat these 2 rows 4 times" counts its rows without numbering them.
    private static func plainRowsBeforeRepeat(_ text: String) -> Int {
        guard let start = text.range(of: repeatedRows, options: [.regularExpression, .caseInsensitive]) else { return 0 }
        return plainRows(String(text[..<start.lowerBound])).reduce(0, +)
    }

    private static let rowWord = #"(?:rows?|rounds?|rnds?)\.?"#

    /// "Repeat rows 1–8 9 times" after rows 1 to 8 have been written out.
    static func rowRepeat(_ text: String) -> (rows: RowRepeat, wording: String)? {
        let lines = text.components(separatedBy: .newlines)
        var end = 0
        for row in lines.compactMap(PatternPlan.writtenRow) {
            if end == 0, row.first > 1, let setup = lines.first, fabric(setup) != nil,
               rowCount(setup) == row.first - 1 { end = row.first - 1 }
            guard row.first == end + 1, !row.separate || row.last == row.first + 1 else { return nil }
            end = row.last
        }
        if end == 0 && PatternPlan.hasLabels(text) { return nil }
        if end == 0 { end = plainRowsBeforeRepeat(text) }
        guard end > 0 else { return nil }
        for line in text.components(separatedBy: CharacterSet(charactersIn: ".;\n"))
        where has(#"\b(?:repeat|rep|work)\b"#, line) && !has(#"^\s*"# + rowWord + #"\s*\d"#, line) {
            var rows: RowRepeat?
            if let g = groups(#"\b"# + rowWord + #"\s*(\d{1,4})\s*(?:[-–—,&]|and|to|through)\s*(\d{1,4})\b"#, line),
                let a = Int(g[1]), let b = Int(g[2])
            {
                if b != a + 1 && has(#"\d\s*(?:and|&|,)\s*\d"#, g[0]) { continue }
                rows = RowRepeat(first: a, last: b)
            } else if let g = groups(
                #"\b(?:last|previous|these|those)\s+(?:("# + number + #")\s+)?(?:rows|rounds|rnds)\b"#, line)
            {
                rows = RowRepeat(first: g[1].isEmpty ? 1 : end - value(g[1]) + 1, last: end)
            } else if let g = groups(#"\b(?:row|round|rnd)\.?\s*(\d{1,4})\b"#, line), let a = Int(g[1]) {
                rows = RowRepeat(first: a, last: a)
            }
            if let rows, rows.first >= 1, rows.first <= rows.last, rows.last == end { return (rows, line) }
        }
        return nil
    }

    struct Targets: Equatable {
        var passes: Int? = nil
        var rowGoal: Int? = nil
        var rowRepeat: RowRepeat? = nil
        var openEnded = false
    }

    /// Where a section ends, read from its wording.
    static func targets(_ text: String, chart: Bool) -> Targets {
        var result = Targets()
        if chart {
            let count = repeats(text)
            result.passes = count ?? 1
            result.openEnded = count == nil && (has(#"\buntil\b"#, text) && lengthGoal(text) != nil || sizedRepeats(text) != nil)
            return result
        }
        let parts = text.components(separatedBy: .newlines).filter { !$0.isEmpty }
        if PatternPlan.sidePair(parts) != nil, parts.count == 3 {
            let cue = parts[2]
            if has(#"^(?:work|repeat)\b[^.;]*\btotal(?: of)?\s+\d+\s+(?:times|repeats)\b"#, cue),
               let count = repeats(cue) {
                result.rowRepeat = RowRepeat(first: 1, last: 2)
                result.rowGoal = count * 2
            }
            if let total = groups(#"^work (?:for )?(\d{1,4}) rows\s*\((\d{1,3}) repeats?\)"#, cue),
               let rows = Int(total[1]), let count = Int(total[2]), count > 0, rows == count * 2 {
                result.rowRepeat = RowRepeat(first: 1, last: 2)
                result.rowGoal = rows
            }
            return result
        }
        if let (rows, wording) = rowRepeat(text) {
            result.rowRepeat = rows
            if sizedRepeats(wording) == nil, var count = repeats(wording) {
                if has(#"\b(?:more|again|additional|further|extra)\b"#, wording) { count += 1 }
                result.rowGoal = min(999_999, rows.goal(passes: count))
            }
            return result
        }
        if PatternPlan.hasLabels(text) {
            // Never use an incidental count from one row as the end of a mixed section.
            var end = 0
            for line in parts {
                guard let row = PatternPlan.writtenRow(line), !row.text.isEmpty,
                      row.first == end + 1, !row.separate || row.last == row.first + 1 else { return result }
                end = row.last
            }
            if end > 0 { result.rowGoal = end }
            return result
        }
        let measured = lengthGoal(text) != nil
        let lines = text.components(separatedBy: .newlines)
        let counts = lines.flatMap { $0.components(separatedBy: ". ") }.compactMap { line -> Int? in
            let plain = plainRows(line)
            return plain.isEmpty ? (fabric(line) == nil ? nil : rowCount(line)) : plain.reduce(0, +)
        }
        let again = has(#"\b(?:repeat|until|times|every|rep\b)"#, text)
        // Repeated rows that could not be worked out have no known end.
        let repeated = has(repeatedRows, text)
        if !measured, !repeated, !counts.isEmpty, counts.count == 1 || !again {
            let total = counts.reduce(0, +)
            result.rowGoal = total > 0 ? min(999_999, total) : nil
        }
        return result
    }
}

/// Which repeat you are on, for the counter beside the rows.
struct RepeatProgress: Equatable {
    /// The row inside this repeat, and how many rows it has.
    var row: Int
    var rows: Int
    var current: Int
    var completed: Int
    /// Nil when the section repeats until it reaches a length.
    var total: Int?

    var finished: Bool { total.map { completed >= $0 } ?? false }
    var title: String { "Repeat \(current)" + (total.map { " of \($0)" } ?? "") }
    var detail: String {
        if finished { return "All \(completed) done" }
        guard let total else { return "\(completed) done" }
        return "\(completed) done, \(total - completed) to go"
    }
}

extension GuideStep {
    func repeatProgress(in charts: [KnittingChart]) -> RepeatProgress? {
        let done = rowsWorked ?? 0
        if let chart = charts.first(where: { $0.id == chartID }) {
            let total = openEnded == true ? nil : (chartPasses ?? 1)
            let completed = min(total ?? .max, done / chart.rows)
            let current = min(total ?? .max, completed + 1)
            let finished = completed == total
            return RepeatProgress(
                row: finished ? chart.rows : 1 + done % chart.rows, rows: chart.rows, current: current,
                completed: completed, total: total)
        }
        guard castOn == nil, let rows = rowRepeat else { return nil }
        let total = rowGoal.map(rows.passes(goal:))
        let completed = min(total ?? .max, rows.completed(done))
        let finished = completed == total
        return RepeatProgress(
            row: rows.patternRow(finished ? max(1, done) : done + 1), rows: rows.last,
            current: min(total ?? .max, completed + 1), completed: completed, total: total)
    }

    /// Nil repeats until you finish the section yourself.
    mutating func setRepeats(_ count: Int?) {
        let count = count.map { min(999, max(1, $0)) }
        if chartID != nil {
            chartPasses = count ?? chartPasses
            openEnded = count == nil ? true : nil
        } else if let rowRepeat {
            rowGoal = count.map(rowRepeat.goal(passes:))
        }
    }

    mutating func apply(_ targets: WorkWording.Targets) {
        if chartID != nil {
            chartPasses = targets.passes
            openEnded = targets.openEnded ? true : nil
        } else {
            rowGoal = targets.rowGoal
            rowRepeat = targets.rowRepeat
        }
    }
}

extension PatternGuide {
    /// Repeat counts such as "9 (10, 11) times" depend on the size. Targets you changed yourself are kept.
    mutating func resize(from old: PatternSizing?) {
        let before = old ?? PatternSizing()
        let after = sizing ?? PatternSizing()
        for i in steps.indices where steps[i].castOn == nil {
            let chart = steps[i].chartID != nil
            let text = steps[i].instruction
            let was = WorkWording.targets(before.render(text), chart: chart)
            let now = WorkWording.targets(after.render(text), chart: chart)
            guard was != now else { continue }
            var expected = steps[i]
            expected.apply(was)
            if expected == steps[i] { steps[i].apply(now) }
        }
    }
}

extension KnittingProject {
    /// Repeats for a chart opened on its own: your own number, or the guide's when every section agrees.
    func plannedRepeats(for chart: KnittingChart) -> Int? {
        if let own = chart.repeatGoal { return own == 0 ? nil : own }
        let uses = (pattern?.steps ?? []).filter { $0.chartID == chart.id }
        guard let first = uses.first, uses.allSatisfy({ $0.openEnded != true && $0.chartPasses == first.chartPasses })
        else { return nil }
        return first.chartPasses ?? 1
    }

    /// What comes after the current section.
    var nextSection: GuideStep? {
        guard let guide = pattern, let i = guide.steps.firstIndex(where: { $0.id == guide.active?.id }) else {
            return nil
        }
        return guide.steps.dropFirst(i + 1).first { !$0.isComplete }
    }
}

extension GuideStep {
    /// When to stop, in a few words: "9 repeats · 72 rows", "18 rows" or "Until 20 cm".
    func stopText(in charts: [KnittingChart], sizing: PatternSizing?) -> String? {
        guard castOn == nil else { return nil }
        if let goal = target(in: charts) {
            let rows = "\(goal) row\(goal == 1 ? "" : "s")"
            guard let total = repeatProgress(in: charts)?.total else { return rows }
            return "\(total) repeat\(total == 1 ? "" : "s") · \(rows)"
        }
        let text = sizing?.render(instruction) ?? instruction
        if let length = WorkWording.lengthGoal(text) { return "Until \(length)" }
        return WorkWording.sizedRepeats(text).map { "Choose a size: \($0)" }
    }
}
