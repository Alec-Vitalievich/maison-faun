import Foundation

struct ChartProposal: Identifiable, Equatable {
    var id = UUID()
    var page: Int
    var title: String
    var grid: DetectedGrid
    var colourwork = false
    var direction = ChartDirection.flatRight
    var confirmed = false
    var needsEdges = false

    func chart(filename: String?) -> KnittingChart {
        var c = KnittingChart(name: title, rows: grid.rows, columns: grid.columns)
        c.id = id
        c.direction = direction
        c.sourcePage = page
        c.colourwork = colourwork
        c.imageFilename = filename
        c.crop = grid.crop
        c.detectionReviewed = false
        c.countsTowardStatistics = true
        return c
    }
}

struct LocatedText {
    var text: String
    var bounds: ChartCrop
}

struct PatternScan {
    var pages: [PatternPage] = []
    var proposals: [ChartProposal] = []
    var title = ""
    var warnings: [String] = []
}

enum PatternPlan {
    private static func groups(_ pattern: String, _ line: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
            let m = re.firstMatch(in: line, range: NSRange(line.startIndex..., in: line))
        else { return nil }
        return (0..<m.numberOfRanges).map { n in
            guard let r = Range(m.range(at: n), in: line) else { return "" }
            return String(line[r])
        }
    }

    private static let caption = #"^\s*(?:chart|diagram|graph|motif)\s+(?:[a-z0-9]{1,3}\b|[a-z][\w -]+)"#
    private static let identifier = #"\b(?:chart|diagram|graph|motif)\s*([a-z]|\d{1,3}|[a-z]\.?\d{1,2})\b"#
    static func patternTitle(_ page: PatternPage?, fallback: String) -> String {
        let titles = page?.text.split(separator: "\n").prefix(5) ?? []
        for line in titles {
            let s = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if (3...70).contains(s.count), s.rangeOfCharacter(from: .letters) != nil,
                groups(
                    #"^(?:instructions|cast[ -]on|co |row|rnd|round|neckline|yoke|directions|body|gauge|sizes?|chart|diagram|materials|yarn|by |page|www\.|https?:)\b"#,
                    s) == nil,
                !s.hasSuffix("."), !s.contains("@")
            {
                return s == s.uppercased() ? s.capitalized : s
            }
        }
        return fallback
    }

    /// Prefer a spatially close label. The text-layer order is a fallback for
    /// pages whose labels were legible in the PDF but absent from Vision.
    static func proposals(grids: [DetectedGrid], page: PatternPage, lines: [LocatedText], offset: Int)
        -> [ChartProposal]
    {
        let captions = page.text.components(separatedBy: .newlines).filter {
            groups(caption, $0) != nil && $0.count <= 110
        }
        return grids.enumerated().map { i, grid in
            let box = grid.crop
            var best: (Double, String)?
            for label in lines {
                let s = label.text.trimmingCharacters(in: .whitespacesAndNewlines)
                let b = label.bounds
                let gap = box.top - b.top - b.height
                guard gap >= -0.009, gap < 0.14, b.left < box.left + box.width,
                    b.left + b.width > box.left - 0.025, (3...110).contains(s.count),
                    s.rangeOfCharacter(from: .letters) != nil, !s.hasSuffix("."),
                    groups(
                        #"^(?:start here|page |row |round |key$|colour \d|color \d|knit |purl |work |repeat |use |follow )"#,
                        s) == nil
                else { continue }
                let priority = groups(caption, s) == nil ? 0.06 : 0
                let score = abs(gap) + abs(b.left - box.left) * 0.25 + priority
                if score < (best?.0 ?? 1) { best = (score, s) }
            }
            let name = best?.1 ?? (captions.indices.contains(i) ? captions[i] : "Chart \(offset+i+1)")
            var c = ChartProposal(page: page.number, title: name, grid: grid)
            c.colourwork = groups(#"\b(colou?r(?:work)?|fair isle|stranded)\b"#, name) != nil
            c.needsEdges =
                box.left < 0.003 || box.top < 0.003 || box.top + box.height > 0.997 || box.left + box.width > 0.997
            return c
        }
    }

    private static func canonical(_ s: String) -> String {
        let words = s.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted)
        return words.filter { !$0.isEmpty && !["pattern", "chart", "diagram", "motif", "the"].contains($0) }
            .map { $0 == "wavy" ? "wave" : $0 }.joined(separator: " ")
    }

    static func matchingChart(_ text: String, charts: [KnittingChart]) -> KnittingChart? {
        if let ref = groups(identifier, text)?[1].lowercased() {
            let candidates = charts.filter { groups(identifier, $0.name)?[1].lowercased() == ref }
            return candidates.count == 1 ? candidates[0] : nil
        }
        let words = " " + canonical(text) + " "
        let matches = charts.filter { chart in
            let name = chart.name.replacingOccurrences(
                of: identifier, with: "", options: [.regularExpression, .caseInsensitive])
            let short = canonical(String(name.prefix(while: { $0 != "(" })))
            return short.count >= 4 && words.contains(" " + short + " ")
        }
        if matches.count == 1 { return matches[0] }
        if charts.count == 1 && groups(#"\b(?:chart|diagram|colo[u]?rwork|fair isle)\b"#, text) != nil {
            return charts[0]
        }
        return nil
    }

    static func castCount(_ text: String) -> Int? {
        guard let g = groups(#"\b(?:cast[ -]+on|co)\s+(\d{1,5})\b(.*)"#, text),
            groups(#"^\s*(?:[\[(]\s*\d|[,/–-]\s*\d|or\s+\d)"#, g[2]) == nil,
            let n = Int(g[1]), n > 0
        else { return nil }
        return n
    }

    static func repeats(_ text: String) -> Int {
        // Only vertical repeats advance the row cursor. A horizontal motif
        // repeated six times across the same round still counts as one row.
        func count(_ word: String) -> Int {
            if let number = Int(word.prefix(while: \.isNumber)) { return max(1, number) }
            return ["thrice", "three times"].contains(word.lowercased()) ? 3 : 2
        }
        let phrase = #"(?:\d{1,3}\s*(?:times|x|repeats)|twice|two times|thrice|three times)"#
        let vertical = #"(?:vertically|in height|in the vertical direction)"#
        if let explicit = groups(#"\b("# + phrase + #")\s+"# + vertical + #"\b"#, text)
            ?? groups(#"\b"# + vertical + #"\s+("# + phrase + #")\b"#, text)
        {
            return count(explicit[1])
        }
        let sentences = text.components(separatedBy: CharacterSet(charactersIn: ".!?\n"))
        for line in sentences {
            if groups(#"\b(?:across|around|horizontally|in width|wide)\b"#, line) != nil { continue }
            if let word = groups(#"\b("# + phrase + #")\b"#, line)?[1] { return count(word) }
        }
        return 1
    }

    static func rowText(_ text: String, row: Int) -> String? {
        for line in text.components(separatedBy: .newlines) {
            guard
                let g = groups(
                    #"^\s*(?:row|round|rnd)s?\.?\s*(\d+)(?:\s*[-–—]\s*(\d+))?\s*(?:\((?:rs|ws)\))?\s*[:.\-–—]\s*(.+)"#,
                    line),
                let a = Int(g[1]), a <= row, row <= (Int(g[2]) ?? a)
            else { continue }
            return g[3]
        }
        return nil
    }

    /// Split at clear changes of work. Keep unrecognised wording with its
    /// neighbours, including every size alternative and simultaneous action.
    static func make(pages: [PatternPage], charts: [KnittingChart]) -> GuideBuilder.Draft {
        var draft = GuideBuilder.build(pages: pages)
        var results: [GuideStep] = []
        for base in draft.steps {
            var chunk = [String]()
            var casting = false
            var linked: KnittingChart?
            var splitCount = 0
            func flush() {
                let instruction = chunk.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !instruction.isEmpty else { return }
                var title = base.title
                if casting {
                    title = "Cast on"
                } else if let chart = linked, splitCount > 0 || title == "Work the pattern" {
                    title = chart.name
                } else if title.lowercased() == "cast on" {
                    title = "First rows"
                }
                var step = GuideStep(
                    title: title, instruction: instruction, pageNumber: base.pageNumber, sourcePages: base.sourcePages)
                if casting {
                    step.castOn = CastOn(target: castCount(instruction))
                } else if let chart = linked {
                    step.chartID = chart.id
                    step.chartPasses = repeats(instruction)
                } else if let g = groups(
                    #"\b(?:work|knit|purl)(?:\s+for)?\s+(\d{1,4})\s+(?:plain )?(?:rows|rnds|rounds)\b"#, instruction),
                    let n = Int(g[1]), n > 0
                {
                    step.rowGoal = n
                } else if groups(#"\b(?:repeat|until|times|every|rep\b)"#, instruction) == nil {
                    let labels = instruction.components(separatedBy: .newlines).compactMap { line -> Int? in
                        guard let g = groups(#"^\s*(?:row|round|rnd)\.?\s*(\d{1,4})\b"#, line) else { return nil }
                        return Int(g[1])
                    }
                    if !labels.isEmpty && labels == Array(1...labels.count) { step.rowGoal = labels.count }
                }
                results.append(step)
                chunk.removeAll()
                linked = nil
                casting = false
                splitCount += 1
            }
            let text = base.instruction.replacingOccurrences(
                of:
                    #"(?i)(?<=[.!?])\s+(?=(?:work|follow|begin|start|read|continue|knit|cast on|bind off|then|next (?:row|round)|(?:from|on|starting (?:on|with)) (?:the )?(?:next )?(?:row|round)|rows?\s+\d+|rounds?\s+\d+)\b)"#,
                with: "\n", options: .regularExpression)
            for line in text.components(separatedBy: .newlines) {
                let isCast = groups(#"^(?:(?:using|with)\b.{0,90}?\b)?(?:cast[ -]+on|co)\s+(?:\d|\()"#, line) != nil
                let change =
                    groups(
                        #"^(?:rows?\s*\d|rounds?\s*\d|rnds?\.?\s*\d|work\b|knit\b|purl\b|begin\b|follow\b|start\b|continue\b|bind off\b|cast off\b)"#,
                        line) != nil
                let chart = matchingChart(line, charts: charts)
                let chartChange =
                    chart != nil && linked?.id != chart?.id
                    && groups(#"^(?:at the same time|simultaneously)"#, line) == nil
                let ends =
                    groups(
                        #"^(?:then\s+)?(?:bind off|cast off|weave in|sew|block\b|(?:continue|work) in (?:stockinette|stocking stitch|ribbing|garter stitch)\b|(?:knit|purl|work) \d+ (?:plain )?(?:rows|rounds)\b)"#,
                        line) != nil
                if !chunk.isEmpty
                    && (isCast || (casting && change) || chartChange || (linked != nil && chart == nil && ends))
                {
                    flush()
                }
                if isCast { casting = true }
                if !casting && linked == nil {
                    linked = chart ?? (splitCount == 0 ? matchingChart(base.title, charts: charts) : nil)
                }
                chunk.append(line)
            }
            flush()
        }
        for chart in charts where !results.contains(where: { $0.chartID == chart.id }) {
            results.append(
                GuideStep(
                    title: chart.name, instruction: "", pageNumber: chart.sourcePage ?? 1, chartID: chart.id,
                    chartPasses: 1))
            draft.warnings.append(
                "Check the position of \(chart.name). No clear written cue was found, so it is at the end.")
        }
        draft.steps = results
        return draft
    }
}

/// The order is the designer's, not an assumed XS-to-XL size chart.
/// Keep the source string immutable so changing sizes is reversible.
struct PatternSizing: Codable, Equatable {
    var order = ""
    var selection: String? = nil

    var labels: [String] {
        let parts = order.split { $0.isWhitespace || ",()[]/;|".contains($0) }.map(String.init)
        guard (2...32).contains(parts.count), Set(parts.map { $0.lowercased() }).count == parts.count,
              parts.allSatisfy({ $0.count <= 24 }) else { return [] }
        return parts
    }

    var selected: String? {
        guard let selection, labels.contains(selection) else { return nil }
        return selection
    }

    static func suggested(_ pages: [PatternPage]) -> Self {
        for page in pages.prefix(5) {
            let lines = page.text.prefix(16000).components(separatedBy: .newlines)
            for (i, line) in lines.enumerated() {
                guard let start = line.range(of: #"(?i)^\s*(?:sizes?|sizing)\b\s*[:–-]?\s*"#,
                                             options: .regularExpression) else { continue }
                var list = String(line[start.upperBound...])
                if list.isEmpty { list = lines.dropFirst(i+1).first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? "" }
                let candidate = Self(order: tidied(list))
                let labels = candidate.labels
                if !labels.isEmpty && labels.allSatisfy({
                    $0.range(of: #"(?i)^(?:[0-9]{1,3}|[0-9]?X{1,6}[SL]?|[SML]|[0-9]XL|[A-Z]|Small|Medium|Large)$"#,
                             options: .regularExpression) != nil
                }) { return Self(order: labels.joined(separator: ", ")) }
            }
        }
        return Self()
    }

    /// Rewrites "Extra Small", "S-M-L" and "34 (36, 38) in" as plain labels.
    private static func tidied(_ list: String) -> String {
        var s = list
        for (words, short) in [(#"(?:extra[ -]?extra|xx)[ -]?"#, "XX"), (#"(?:extra|x)[ -]?"#, "X")] {
            s = s.replacingOccurrences(of: #"(?i)\b"# + words + #"small\b"#, with: short + "S", options: .regularExpression)
            s = s.replacingOccurrences(of: #"(?i)\b"# + words + #"large\b"#, with: short + "L", options: .regularExpression)
        }
        s = s.replacingOccurrences(of: #"(?i)(?<=[0-9)\]])\s*(?:inches|inch|in|cm|")(?![a-z]).*$"#, with: "", options: .regularExpression)
        // Two labels, such as XS-XL, are a range with sizes missing in between.
        let label = #"(?:[0-9]?X{0,6}[SL]|M)"#
        if s.range(of: #"(?i)^\s*"# + label + #"(?:\s*[-–]\s*"# + label + #"){2,}\s*$"#, options: .regularExpression) != nil {
            s = s.replacingOccurrences(of: #"[-–]"#, with: ",", options: .regularExpression)
        }
        return s
    }

    // Match a complete group before checking its length. Do not consume plain
    // comma lists, row ranges, stitch repeats or a single fraction.
    private static let fraction = "[¼½¾⅓⅔⅛⅜⅝⅞]"
    private static let number = #"(?:[0-9]{1,6}(?:\.[0-9]{1,3}|[ \u00A0]?"# + fraction + ")?|" + fraction + ")"
    private static let digits = try! NSRegularExpression(pattern: number)
    private static let alternatives: NSRegularExpression = {
        let n = number
        let space = #"[ \t\u00A0]*"#
        let sep = #"(?:[ \t\u00A0]+|[ \t\u00A0]*[,;:/][ \t\u00A0]*)"#
        let list = n + "(?:" + sep + n + ")*"
        func group(_ items: String) -> String {
            let inner = space + items + space
            return #"(?:\("# + inner + #"\)|\["# + inner + #"\])"#
        }
        let bracket = group(list)
        let tail = "(?:" + space + bracket + "(?:" + space + n + ")?)*"
        // Hyphenated runs need a unit to distinguish them from ranges and dates.
        let measured = n + "(?:" + space + "[-–]" + space + n + "){2,}"
            + #"(?=(?i:[ \t]*(?:sts?|stitches|rows|rounds|rnds|cm|mm|inches|times)\b))"#
        let series = "(?:" + n + space + bracket + "(?:" + space + n + ")?" + tail
            + "|" + bracket + "(?:" + space + n + ")?" + tail
            + "|" + measured + "|" + n + "(?:" + space + "/" + space + n + "){2,})"
        return try! NSRegularExpression(pattern: #"(?<![0-9./–—-]|"# + fraction + ")" + series + #"(?![0-9/–—-]|\.[0-9]|"# + fraction + ")")
    }()

    func render(_ text: String) -> String {
        let names = labels
        guard let selection, let index = names.firstIndex(of: selection),
              text.contains("(") || text.contains("[") || text.contains("/")
                || text.contains("-") || text.contains("–") else { return text }
        let source = text as NSString
        let output = NSMutableString(string: text)
        for match in Self.alternatives.matches(in: text, range: NSRange(location: 0, length: source.length)).reversed() {
            let values = Self.digits.matches(in: text, range: match.range)
            guard values.count == names.count else { continue }
            let raw = source.substring(with: match.range)
            // A lone parenthesised list can be the tail of an unmatched series.
            if raw.first == "(" || raw.first == "[" {
                let before = source.substring(with: NSRange(location: max(0, match.range.location-12),
                                                            length: min(12, match.range.location)))
                if before.range(of: "(?:[0-9)\\]]|" + Self.fraction + #")\s*$"#, options: .regularExpression) != nil { continue }
            }
            output.replaceCharacters(in: match.range, with: source.substring(with: values[index].range))
        }
        return output as String
    }

    func castTarget(_ step: GuideStep) -> Int? {
        guard step.castOn != nil, selection != nil else { return nil }
        let text = render(step.instruction)
        guard text != step.instruction, PatternPlan.castCount(step.instruction) == nil else { return nil }
        return PatternPlan.castCount(text)
    }
}

extension PatternGuide {
    func wording(_ text: String) -> String { sizing?.render(text) ?? text }
}
