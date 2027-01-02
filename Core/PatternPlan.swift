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
    var confidence: Float = 1
}

struct PatternScan {
    var reviews: [ReadingCheck] = []
    var pages: [PatternPage] = []
    var proposals: [ChartProposal] = []
    var title = ""
    var warnings: [String] = []

    /// A pattern can have a circular body and flat sleeves. Prefer the chart's
    /// own caption, then its page. Only use an unambiguous document-wide hint.
    mutating func suggestDirections() {
        guard !proposals.isEmpty else { return }
        func hints(_ text: String) -> Set<ChartDirection> {
            var result = Set<ChartDirection>()
            if text.range(of: #"(?i)\b(in the round|(?:round|rnd)\.?\s*1)\b"#, options: .regularExpression) != nil {
                result.insert(.round)
            }
            if text.range(of: #"(?i)\b(flat|back and forth|row\s*1)\b"#, options: .regularExpression) != nil {
                result.insert(.flatRight)
            }
            return result
        }
        let pageHints = pages.map { ($0.number, hints($0.text)) }
        let whole = pageHints.reduce(into: Set<ChartDirection>()) { $0.formUnion($1.1) }
        for i in proposals.indices {
            let item = proposals[i]
            var local = hints(item.title)
            if local.isEmpty { local = pageHints.first { $0.0 == item.page }?.1 ?? [] }
            if local.isEmpty { local = whole }
            if local.count == 1, let direction = local.first {
                proposals[i].direction = direction
            } else if local.count > 1 {
                warnings.append("Check the direction of \(item.title) on page \(item.page). The pattern mentions both rows and rounds.")
            }
        }
    }
}

enum PatternPlan {
    private static func groups(_ pattern: String, _ line: String) -> [String]? { WorkWording.groups(pattern, line) }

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
        // "The 12-stitch motif 8 times" is a count, not a chart called 8.
        let count = #"(?!\s*(?:times|repeats|[x×]|sts?|stitches)\b)"#
        let named = #"\b(?:chart|diagram)\s*([a-z]|\d{1,3}|[a-z]\.?\d{1,2})\b"#
        if let ref = (groups(named + count, text) ?? groups(identifier + count, text))?[1].lowercased() {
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
        let singleLine = text.components(separatedBy: .newlines).joined(separator: " ")
        guard let g = groups(#"\b(?:cast[ -]+on|co)\s+(\d{1,5})\b(.*)"#, singleLine),
              groups(#"^\s*(?:[\[({]|\d|[.,/;:–—-]\s*\d|or\s+\d|[^\s\w]{1,3}\s*\d)"#, g[2]) == nil,
              groups(#"^\s*(?:more|extra|additional|last|knit|purl)\b"#, g[2]) == nil,
              groups(#"^\s*(?:$|(?:new\s+)?(?:sts?|stitches|stitch)\b|[.,;:]|(?:using|with|loosely|on|onto|for|and|in|to)\b)"#, g[2]) != nil,
              let n = Int(g[1]), n > 0
        else { return nil }
        return n
    }

    static func repeats(_ text: String) -> Int { WorkWording.repeats(text) ?? 1 }

    /// Use the same labels for display, speech, section boundaries and repeat arithmetic.
    struct WrittenRow {
        let first: Int
        let last: Int
        let separate: Bool
        let text: String

        func contains(_ row: Int) -> Bool {
            separate ? row == first || row == last : first...last ~= row
        }
    }

    private static let rowLabel = try! NSRegularExpression(
        pattern: #"^\s*(?:\*?\s*(?:rows?|rounds?|rnds?)\.?\s*(\d{1,4})(?:\s*([-–—,&]|and|to|through)\s*(\d{1,4}))?|(\d{1,4})(?:st|nd|rd|th)\s+(?:row|round|rnd)\.?)\s*(?:[\[(]?\s*(?:[rw]s|(?:is\s+from\s+the\s+)?(?:right|wrong)[ -]side)\s*[\])]?)?\s*[:.\-–—]\s*(.*)$"#,
        options: .caseInsensitive)

    static func writtenRow(_ line: String) -> WrittenRow? {
        let source = line as NSString
        guard let m = rowLabel.firstMatch(in: line, range: NSRange(location: 0, length: source.length)) else { return nil }
        func field(_ i: Int) -> String {
            let range = m.range(at: i)
            return range.location == NSNotFound ? "" : source.substring(with: range)
        }
        guard let first = Int(field(1)) ?? Int(field(4)), first > 0 else { return nil }
        let last = Int(field(3)) ?? first
        guard last >= first else { return nil }
        return WrittenRow(first: first, last: last, separate: [",", "&", "and"].contains(field(2).lowercased()), text: field(5))
    }

    static func rowText(_ text: String, row: Int) -> String? {
        let lines = text.components(separatedBy: .newlines)
        let rows = lines.compactMap(writtenRow)
        let matches = rows.filter { $0.contains(row) }
        if matches.count == 1, !matches[0].text.isEmpty { return matches[0].text }
        // Only use introductory rows when their explicit count bridges the entire gap.
        if let first = rows.first, first.first > row, row > 0,
           let setup = lines.first, WorkWording.rowCount(setup) == first.first - 1,
           WorkWording.fabric(setup) != nil { return setup }
        if rows.isEmpty, row == 1 || row == 2, let pair = sidePair(lines),
           WorkWording.targets(text, chart: false).rowRepeat != nil { return pair[row - 1] }
        return nil
    }

    static func sidePair(_ lines: [String]) -> [String]? {
        let lines = lines.filter { !$0.isEmpty }
        guard lines.count >= 3, lines[0].hasPrefix("*"),
              let a = groups(#"^\*\s*(RS|WS)(?:\s+row)?\s*:\s*(.+)"#, lines[0]),
              let b = groups(#"^(RS|WS)(?:\s+row)?\s*:\s*(.+)\*\s*$"#, lines[1]),
              a[1].lowercased() != b[1].lowercased(),
              groups(#"^(?:work|repeat|rep)\b"#, lines[2]) != nil else { return nil }
        return Array(lines.prefix(2))
    }

    static func hasLabels(_ text: String) -> Bool {
        groups(#"(?m)^\s*(?:\*?\s*(?:row|round|rnd)s?\.?\s*\d|\d+(?:st|nd|rd|th)\s+(?:row|round|rnd)\b)"#, text) != nil
    }

    private static func works(_ line: String) -> Bool {
        groups(#"^(?:then\s+)?(?:work(?! as follows)|knit|purl|k\s?\d|p\s?\d|rows?|rounds?|rnds?|join|pick up|begin|start|continue|repeat|place|slip|make|bind off|cast off)\b"#, line) != nil
    }
    private static func plainRows(_ line: String) -> Bool {
        groups(#"^(?:then\s+)?(?:knit|purl|work) \d+ (?:plain )?(?:rows?|rounds?|rnds?)\b"#, line) != nil
    }
    /// "Work 1 round in stockinette, decreasing on each side of each chart" is no longer the chart itself.
    private static func leavesChart(_ line: String) -> Bool {
        if groups(#"\b(?:https?:|www\.|youtu|videos?\b)"#, line) != nil { return true }
        return plainRows(line) && WorkWording.fabric(line) != nil
            && groups(#"\b(?:of|from|in|following) (?:the )?(?:charts?|diagrams?)\b|\b(?:chart|diagram) [a-z0-9]{1,2}\b"#, line) == nil
    }
    /// "Work garter stitch in the round, as follows:" with its rounds written out below.
    private static func startsFabric(_ line: String) -> Bool {
        WorkWording.fabric(line) != nil
            && groups(#"^(?:then\s+)?(?:work|knit)\s+(?:in\s+)?(?:\S+\s+){0,3}(?:rib|garter|stockinette|stocking|st\.? st|moss|seed)\w*\b.*\b(?:as follows|thus)\W*$"#, line) != nil
    }
    /// "Repeat these 2 rounds 3 times (= 6 rounds, or 3 garter ridges)" finishes the rows above it.
    private static func repeatsRows(_ line: String) -> Bool {
        groups(#"^(?:then\s+)?(?:repeat|rep)\b.{0,24}\b(?:rows?|rounds?|rnds?)\b"#, line) != nil
    }
    /// "Knit to 5 sts beyond the marker, German short row turn", and the lines that carry the short rows on.
    private static func shortRows(_ line: String) -> Bool {
        groups(#"\bshort[ -]rows?\b"#, line) != nil && groups(#"\b(?:turn(?:s|ed|ing)?|wrap|w\s?&\s?t)\b"#, line) != nil
    }
    /// "Now knit in the round with no shaping for 4 cm" is worked over all the stitches again.
    private static func afterShortRows(_ line: String) -> Bool {
        groups(#"\bshort[ -]rows?\b|\bturn\b|\bw\s?&\s?t\b|\b(?:in this (?:manner|way)|as (?:set|established))\b"#, line) == nil
            && groups(#"^(?:(?:then|now)\s+)?(?:knit|purl|work|continue)\b"#, line) != nil
            && (groups(#"\b(?:in the round|back and forth|even|straight|(?:no|without)(?: \w+)? shaping)\b"#, line) != nil
                || WorkWording.isFabricWork(line) || plainRows(line))
    }
    private static func preparing(_ line: String) -> Bool {
        groups(#"^(?:then\s+)?(?:change|switch) (?:back )?to\b[^.]*\.?$"#, line) != nil && !WorkWording.isFabricWork(line)
    }

    /// One sentence can hold two stages: "work Chart A twice, then work 2x2 rib for 20 cm".
    private static func stages(_ line: String, charts: [KnittingChart]) -> [String] {
        guard groups(#"^\s*(?:rows?|rounds?|rnds?)\.?\s*\d|\*|^(?:at the same time|simultaneously)"#, line) == nil,
            let re = try? NSRegularExpression(
                pattern: #"[,;]?\s+(?:and\s+)?then\s+(?=(?:work|knit|purl|follow|continue|begin|start|change|switch|repeat)\b)"#,
                options: .caseInsensitive)
        else { return [line] }
        let source = line as NSString
        for match in re.matches(in: line, range: NSRange(location: 0, length: source.length)) {
            let head = source.substring(to: match.range.location)
            let tail = source.substring(from: match.range.location + match.range.length)
            let next = matchingChart(tail, charts: charts)
            let here = matchingChart(head, charts: charts)
            if WorkWording.isFabricWork(tail) || plainRows(tail) || (next != nil && next?.id != here?.id) {
                return [head] + stages(tail.prefix(1).uppercased() + tail.dropFirst(), charts: charts)
            }
        }
        return [line]
    }

    /// Split at clear changes of work. Keep unrecognised wording with its
    /// neighbours, including every size alternative and simultaneous action.
    static func make(pages: [PatternPage], charts: [KnittingChart]) -> GuideBuilder.Draft {
        var draft = GuideBuilder.build(pages: pages)
        for step in draft.steps {
            if let issue = StitchBalance.discrepancy(step.instruction) {
                draft.warnings.append("Page \(step.pageNumber) • \(issue)")
            }
        }
        var results: [GuideStep] = []
        var notes: Set<UUID> = []
        for base in draft.steps {
            var chunk = [String]()
            var casting = false
            var linked: KnittingChart?
            // A length or row count has been given, so the next kind of work is a section of its own.
            var measured = false
            var fabric: String?
            var splitCount = 0
            var writtenEnd = 0
            var paired = false
            var nextPage = base.pageNumber
            var turning = false
            var turned = false
            func flush(last: Bool = false) {
                // "Change to 4 mm needles" gets ready for whatever comes next.
                var ahead = [String]()
                while !last, chunk.count > 1, let line = chunk.last, preparing(line) { ahead.insert(chunk.removeLast(), at: 0) }
                let instruction = chunk.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !instruction.isEmpty else { return }
                let generic = base.title == "Work the pattern" || base.title.lowercased() == "cast on"
                var title = base.title
                if casting {
                    title = "Cast on"
                } else if let chart = linked, splitCount > 0 || title == "Work the pattern" {
                    title = chart.name
                } else if let fabric, linked == nil, groups(#"\brib"#, title) == nil {
                    title = generic || splitCount > 1 ? fabric : base.title + " · " + fabric
                } else if splitCount > 0, groups(#"^(?:bind|cast) off\b"#, instruction) != nil {
                    title = "Bind off"
                } else if title.lowercased() == "cast on" {
                    title = "First rows"
                }
                if !casting, linked == nil {
                    let named = groups(#"\bshort[ -]rows?\b"#, base.title) != nil
                    if turning && !named {
                        title = generic ? "Short rows" : base.title + " · Short rows"
                    } else if turned && !turning && named && title == base.title {
                        title = "After the short rows"
                    }
                }
                // Subsections can start on a later page than the main heading.
                if (base.sourcePages?.count ?? 0) > 1 {
                    let start = instruction.split(whereSeparator: \.isWhitespace).prefix(5).joined(separator: " ")
                    if let page = pages.first(where: {
                        $0.number >= nextPage && base.sourcePages?.contains($0.number) == true &&
                        $0.text.split(whereSeparator: \.isWhitespace).joined(separator: " ").contains(start)
                    }) { nextPage = page.number }
                }
                var step = GuideStep(
                    title: title, instruction: instruction, pageNumber: nextPage, sourcePages: base.sourcePages)
                if casting {
                    step.castOn = CastOn(target: castCount(instruction))
                } else {
                    step.chartID = linked?.id
                    step.apply(WorkWording.targets(instruction, chart: linked != nil))
                    if draft.chartNotes.contains(base.id) { notes.insert(step.id) }
                }
                results.append(step)
                chunk = ahead
                writtenEnd = 0
                paired = false
                linked = nil
                casting = false
                measured = false
                fabric = nil
                turned = turned || turning
                turning = false
                splitCount += 1
            }
            let text = base.instruction.replacingOccurrences(
                of:
                    #"(?i)(?<=[.!?])\s+(?=(?:work|follow|begin|start|read|continue|knit|purl|cast on|bind off|cast off|change to|switch to|then|now (?:knit|purl|work|continue)|\d+\s*[x×]\s*\d+\s+rib|rib(?:bing)?\b|next (?:row|round)|(?:from|on|starting (?:on|with)) (?:the )?(?:next )?(?:row|round)|rows?\s+\d+|rounds?\s+\d+|(?:chart|diagram)\s+[a-z0-9]{1,2}\b|(?:the|with|using)\b[^.!?\n]{0,90}\brib|the\b[^.!?\n]{0,60}\b(?:chart|diagram)\s+[a-z0-9]{1,2})\b)"#,
                with: "\n", options: .regularExpression)
            let lines = text.components(separatedBy: .newlines).flatMap { stages($0, charts: charts) }.filter { !$0.isEmpty }
            for (position, line) in lines.enumerated() {
                let label = writtenRow(line)
                let startsPair = groups(#"^\*\s*(rs|ws)(?:\s+row)?\s*:"#, line) != nil
                let followsRows = groups(#"^(?:(?:cast|bind) off|after (?:the )?repeat|now (?:work|knit|purl)|you should now|cut|weave in|sew)\b"#, line) != nil
                let setup = label.map {
                    $0.first > 1 && writtenEnd == 0 && WorkWording.rowCount(chunk.last ?? "") == $0.first - 1
                } ?? false
                let beginsSetup = position + 1 < lines.count && WorkWording.fabric(line) != nil &&
                    writtenRow(lines[position + 1]).map { $0.first > 1 && WorkWording.rowCount(line) == $0.first - 1 } == true
                let reset = label.map { $0.first == 1 && writtenEnd > 0 } ?? false
                let leavesGrid = linked != nil && label != nil && matchingChart(line, charts: charts) == nil
                let shaped = groups(#"^(?:\{?\w+\s+instructions:|now the .{0,30}shaping begins\b)"#, line) != nil
                let movesPastCast = casting && groups(#"^(?:\*[kp]\d|pick up\b|repeat\b)"#, line) != nil
                let introducesRows = label?.first == 1 && (chunk.last ?? "").hasSuffix(":")
                let firstAfterWork = label?.first == 1 && writtenEnd == 0 && !chunk.allSatisfy(preparing)
                    && !introducesRows && (measured || chunk.contains(where: works)
                        || chunk.contains { groups(#"^after (?:the )?repeat"#, $0) != nil })
                if !chunk.isEmpty && (beginsSetup || reset || leavesGrid || startsPair || shaped || movesPastCast
                    || ((writtenEnd > 0 || paired) && followsRows) || firstAfterWork) {
                    flush()
                }
                let isCast = groups(#"^(?:\d+[.)]\s*|\d+\s+(?=using\b|with\b))?(?:(?:using|with)\b.{0,120}?\b)?(?:loosely\s+)?(?:cast[ -]+on|co)\s+(?:\d|\()"#, line) != nil
                let together = groups(#"^(?:at the same time|simultaneously|while)\b"#, line) != nil
                let chart = leavesChart(line) ? nil : matchingChart(line, charts: charts)
                let fabricWork =
                    chart == nil && !together && !isCast && !repeatsRows(line)
                    && (WorkWording.isFabricWork(line) || startsFabric(line))
                let change =
                    fabricWork
                    || groups(
                        #"^(?:rows?\s*\d|rounds?\s*\d|rnds?\.?\s*\d|work\b|knit\b|purl\b|begin\b|follow\b|start\b|continue\b|bind off\b|cast off\b)"#,
                        line) != nil
                let chartChange = chart != nil && linked?.id != chart?.id && !together
                let ends =
                    groups(
                        #"^(?:then\s+)?(?:bind off|cast off|weave in|sew|block\b|(?:continue|work|knit) in [^.]{0,30}\b(?:stockinette|stocking st(?:itch)?|st st|rib(?:bing)?|garter(?: st(?:itch)?)?|(?:moss|seed) st(?:itch)?)\b)"#,
                        line) != nil || plainRows(line)
                // After "20 cm of ribbing", anything that moves the work on is the next section.
                let movesOn =
                    groups(
                        #"^(?:then\s+)?(?:change to|switch to|divide|separate|increase|decrease|shape|next (?:row|round|rnd)|(?:row|round|rnd)\.?\s*1\b|(?:work|knit) (?:even|straight)|begin|start)\b"#,
                        line) != nil && !(chunk.last ?? "").hasSuffix(":")
                    && groups(#"\b(?:as follows|as set|thus)\W*$"#, chunk.last ?? "") == nil
                let carriesOn = groups(#"^(?:repeat|rep|end|ending|continue|cont)\b"#, line) != nil
                let rowsWritten = chunk.contains {
                    groups(#"^\s*(?:rows?|rounds?|rnds?)\.?\s*\d"#, $0) != nil || WorkWording.rowCount($0) != nil
                }
                // An introduction such as "The poncho is worked in the round" belongs with the cast-on.
                let introduces = isCast && splitCount == 0 && !casting && linked == nil && !measured && !rowsWritten && !chunk.contains(where: works)
                if !introducesRows && !setup && !(writtenEnd > 0 && label != nil)
                    && !chunk.allSatisfy(preparing) && !introduces
                    && (isCast || (casting && change) || chartChange || (turning && !together && afterShortRows(line))
                        || (linked != nil && chart == nil && !together && (ends || fabricWork))
                        || (linked == nil && measured && !together && (movesOn || (ends && !carriesOn)))
                        || (fabricWork && (measured || rowsWritten && !carriesOn)))
                {
                    flush()
                }
                if let label { writtenEnd = label.last }
                if startsPair { paired = true }
                if isCast { casting = true }
                if !casting && linked == nil && !fabricWork {
                    linked = chart ?? (label == nil && splitCount == 0 && chunk.isEmpty && !ends ? matchingChart(base.title, charts: charts) : nil)
                }
                if !casting && linked == nil && shortRows(line) { turning = true }
                if fabricWork && !casting {
                    measured = true
                    fabric = WorkWording.fabric(line)
                }
                chunk.append(line)
            }
            flush(last: true)
        }
        // A chart's own page may say how often to work it. Prefer the place where the instructions use the chart.
        for note in results where notes.contains(note.id) {
            guard let i = results.firstIndex(where: { $0.chartID == note.chartID && !notes.contains($0.id) }) else {
                continue
            }
            if WorkWording.repeats(results[i].instruction) == nil && results[i].openEnded != true {
                results[i].chartPasses = note.chartPasses
                results[i].instruction += "\n" + note.instruction
            } else {
                draft.reference += "\n" + note.instruction
            }
            results.removeAll { $0.id == note.id }
        }
        for chart in charts where !results.contains(where: { $0.chartID == chart.id }) {
            // Unnamed diagrams often illustrate the printed rows on that page.
            // Never treat a matching height alone as proof of a second pass.
            let alongside = results.contains {
                $0.pageNumber == chart.sourcePage && $0.chartID == nil && $0.rowGoal == chart.rows
                    && hasLabels($0.instruction)
            }
            let caution = alongside
                ? "Check the PDF before knitting. This chart may illustrate rows already worked on this page."
                : ""
            results.append(
                GuideStep(
                    title: chart.name, instruction: caution, pageNumber: chart.sourcePage ?? 1, chartID: chart.id,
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
        let fields = order.split { $0.isWhitespace || ",()[]{};|".contains($0) }.map(String.init)
        // Combined sizes are one position when interspersed with other garment sizes.
        // An order written entirely as S/M/L still uses slash separators.
        let parts: [String] = fields.flatMap { field -> [String] in
            if fields.count > 1 && WorkWording.has(#"^[0-9]?x{0,6}[sml]/[0-9]?x{0,6}[sml]$"#, field) {
                return [field]
            }
            return field.split(separator: "/").map(String.init)
        }
        guard (2...32).contains(parts.count), Set(parts.map { $0.lowercased() }).count == parts.count,
              parts.allSatisfy({ $0.count <= 24 }) else { return [] }
        return parts
    }

    var selected: String? {
        guard let selection, labels.contains(selection) else { return nil }
        return selection
    }

    static func suggested(_ pages: [PatternPage]) -> Self {
        for page in pages {
            let lines = page.text.prefix(16000).components(separatedBy: .newlines)
            for (i, line) in lines.enumerated() {
                guard let start = line.range(of: #"(?i)^\s*(?:sizes?|sizing)\b\s*[:–-]?\s*"#,
                                             options: .regularExpression) else { continue }
                if page.number > 5 && !WorkWording.has(#"^\s*sizes\b"#, line) { continue }
                var list = String(line[start.upperBound...])
                var next = i+1
                if list.isEmpty {
                    while next < lines.count && lines[next].trimmingCharacters(in: .whitespaces).isEmpty { next += 1 }
                    guard next < lines.count else { continue }
                    list = lines[next]
                    next += 1
                }
                // Only join a neighbouring line when the syntax requires a continuation.
                if needsMore(list), next < lines.count { list += " " + lines[next] }
                guard balanced(list), !needsMore(list) else { continue }
                let candidate = Self(order: tidied(list))
                let labels = candidate.labels
                if !labels.isEmpty && labels.allSatisfy({
                    $0.range(of: #"(?i)^(?:[0-9]?X{0,6}[SML]/[0-9]?X{0,6}[SML]|[0-9]{1,3}|[0-9]?X{1,6}[SL]?|[SML]|[0-9]XL|[A-Z]|Small|Medium|Large)$"#,
                             options: .regularExpression) != nil
                }) { return Self(order: labels.joined(separator: ", ")) }
            }
        }
        return Self()
    }

    private static func needsMore(_ list: String) -> Bool {
        !balanced(list) || WorkWording.has(#"[,;/]\s*$"#, list)
    }

    private static func balanced(_ list: String) -> Bool {
        var stack = [Character]()
        let pairs: [Character: Character] = ["(": ")", "[": "]", "{": "}"]
        for c in list {
            if let close = pairs[c] { stack.append(close) }
            else if ")]}".contains(c), stack.popLast() != c { return false }
        }
        return stack.isEmpty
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
            return #"(?:\("# + inner + #"\)|\["# + inner + #"\]|\{"# + inner + #"\})"#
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
                || text.contains("{") || text.contains(",") || text.contains("-") || text.contains("–") || text.contains("—") else { return text }
        let source = text as NSString
        let output = NSMutableString(string: text)
        for match in Self.alternatives.matches(in: text, range: NSRange(location: 0, length: source.length)).reversed() {
            let values = Self.digits.matches(in: text, range: match.range)
            guard values.count == names.count else { continue }
            let raw = source.substring(with: match.range)
            let end = NSMaxRange(match.range)
            let after = source.substring(with: NSRange(location: end, length: min(20, source.length-end)))
            if WorkWording.has(#"^\s*[\[({]\s*\d"#, after) { continue }
            // A lone parenthesised list can be the tail of an unmatched series.
            if raw.first == "(" || raw.first == "[" || raw.first == "{" {
                let before = source.substring(with: NSRange(location: max(0, match.range.location-12),
                                                            length: min(12, match.range.location)))
                if before.range(of: "(?:[0-9)}\\]]|" + Self.fraction + #")\s*$"#, options: .regularExpression) != nil { continue }
            }
            output.replaceCharacters(in: match.range, with: source.substring(with: values[index].range))
        }
        // A comma series is only eligible as a complete cast-on list followed by a stitch unit.
        let countList = #"\b(?:cast[ -]+on|co)[ \t]+([0-9]{1,5}(?:[ \t]*,[ \t]*[0-9]{1,5}){2,})[ \t]+(?:stitches|sts)\b"#
        if names.count >= 3, text.contains(","), let re = try? NSRegularExpression(pattern: countList, options: .caseInsensitive) {
            let before = output as String
            for hit in re.matches(in: before, range: NSRange(before.startIndex..., in: before)).reversed() {
                let digits = Self.digits.matches(in: before, range: hit.range(at: 1))
                guard digits.count == names.count else { continue }
                output.replaceCharacters(in: hit.range(at: 1), with: (before as NSString).substring(with: digits[index].range))
            }
        }
        return selectedBranches(output as String, index: index)
    }

    /// Narrow only a complete, unambiguous set of size paths. Keep shared instructions.
    private func selectedBranches(_ text: String, index: Int) -> String {
        let lines = text.components(separatedBy: "\n")
        let names = labels.map { $0.lowercased() }
        var branches = [Int: ClosedRange<Int>]()
        var covered = Set<Int>()
        for (i, line) in lines.enumerated() {
            guard let g = WorkWording.groups(#"^\s*(?:sizes?\s+)?([0-9]?x{0,6}[sml])\s*[-–—]\s*([0-9]?x{0,6}[sml])\s*:"#, line) else { continue }
            guard let a = names.firstIndex(of: g[1].lowercased()), let b = names.firstIndex(of: g[2].lowercased()),
                  a <= b, covered.isDisjoint(with: a...b) else { return text }
            covered.formUnion(a...b)
            branches[i] = a...b
        }
        guard branches.count > 1, covered.count == names.count,
              let first = branches.keys.min(), let last = branches.keys.max(),
              (first...last).allSatisfy({ branches[$0] != nil || lines[$0].isEmpty }) else { return text }
        return lines.indices.filter { branches[$0]?.contains(index) ?? true }.map { lines[$0] }.joined(separator: "\n")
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

// Import-only evidence. Recognition never overwrites an existing line or saved project.
struct ReadingCheck: Identifiable, Equatable {
    var id = UUID()
    let page: Int
    let line: Int
    let bounds: ChartCrop
    let original: String
    let other: String?
    let reason: String
    let needsDecision: Bool
    var accepted: String? = nil
}

extension PatternScan {
    var pendingCounts: Int { reviews.filter { $0.needsDecision && $0.accepted == nil }.count }

    // Line offsets stay stable even if the same text occurs on multiple rows or pages.
    @discardableResult
    mutating func confirmReading(_ id: UUID, text: String) -> Bool {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean.rangeOfCharacter(from: .newlines) == nil,
              let i = reviews.firstIndex(where: { $0.id == id }),
              let p = pages.firstIndex(where: { $0.number == reviews[i].page }) else { return false }
        let item = reviews[i]
        var lines = pages[p].text.components(separatedBy: "\n")
        guard lines.indices.contains(item.line), lines[item.line] == (item.accepted ?? item.original) else { return false }
        lines[item.line] = clean
        pages[p].text = lines.joined(separator: "\n")
        reviews[i].accepted = clean
        return true
    }
}

enum ReadingAudit {
    static let suspicious = #"\b(?:[kp][al]|m[il][lr]|[kp]s[0-9]+)\b|\b[a-z]l(?=\s*\(\s*=\s*[0-9])"#
    static let cast = #"\b(?:cast[ -]+on|co)\s*[\[({]?\s*(?:o\b|\d+)"#
    static let uncertainCount = #"\b(?:cast[ -]+on|co)\s+(?:[oO]\b|\d{1,5}(?:\s+|\s*[^\w\s,;:/(){}\[\]–—-]{1,3}\s*)\d|\d{1,5}[a-z]\s+\d)"#
    static let instruction = #"\b(?:rows?|rounds?|rnds?)\.?\s*\d|\b(?:[kp]\d+|ssk|k2tog|p2tog|m1[lr]|yo|sl\d+|[ct]\d+[fb])\b"#
    static let sizes = #"^\s*sizes?\s*[:–-]"#

    static func shouldRetry(_ lines: [LocatedText]) -> Bool {
        lines.isEmpty || lines.contains { line in
            WorkWording.has(cast, line.text) || WorkWording.has(suspicious, line.text)
                || WorkWording.has(sizes, line.text)
                || (line.confidence < 0.80 && WorkWording.has(instruction, line.text))
        }
    }

    // Require substantial agreement in both directions. A row beside a chart can share
    // a baseline with a completely unrelated caption. Reject merged and split lines.
    static func aligned(_ box: ChartCrop, _ alternatives: [LocatedText]) -> LocatedText? {
        var found: LocatedText?
        for other in alternatives {
            let b = other.bounds
            let w = min(box.left+box.width, b.left+b.width) - max(box.left, b.left)
            let h = min(box.top+box.height, b.top+b.height) - max(box.top, b.top)
            guard w > 0.65 * max(box.width, b.width), h > 0.5 * max(box.height, b.height) else { continue }
            if found != nil { return nil }
            found = other
        }
        return found
    }

    // Compare the cast-on clause separately from the row number and needle size.
    // A different row number still merits a stitch review.
    private static func castDigits(_ line: String) -> [String]? {
        guard let fields = WorkWording.groups(#"\b(?:cast[ -]+on|co)\s+(.{1,180}?)\s+(?:stitches|stitch|sts?)\b"#, line) else { return nil }
        return fields[1].split { !$0.isNumber }.map(String.init)
    }

    // A reader can mark an unpunctuated list as size choices after checking the PDF.
    // Never infer the order or silently interpret a run of digits as a choice.
    static func separatedCounts(_ line: String) -> String? {
        let pattern = #"(?i)\b(?:cast[ -]+on|co)\s+([0-9]{1,5}(?:[ \t]+[0-9]{1,5}){2,31})\s+(?:stitches|sts)\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let hit = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              let range = Range(hit.range(at: 1), in: line) else { return nil }
        let list = line[range].split(whereSeparator: { $0.isWhitespace }).joined(separator: ", ")
        return line.replacingCharacters(in: range, with: list)
    }

    static func checks(page: Int, lines: [LocatedText], retry: [LocatedText]) -> [ReadingCheck] {
        func numbers(_ s: String) -> [String] { s.split { !$0.isNumber }.map(String.init) }
        func compact(_ s: String) -> String { s.lowercased().filter { !$0.isWhitespace } }
        var output = [ReadingCheck]()
        for (index, line) in lines.enumerated() {
            let text = line.text
            let match = aligned(line.bounds, retry)
            let other = match.flatMap { compact($0.text) != compact(text) ? $0.text : nil }
            let changed = other.map { numbers($0) != numbers(text) } ?? false
            let isCast = WorkWording.has(cast, text) || (other.map { WorkWording.has(cast, $0) } ?? false)
            let isSize = WorkWording.has(sizes, text)
            let symbol = WorkWording.groups(suspicious, text)?.first
            let isRow = WorkWording.has(instruction, text)
            var castChanged = changed
            if isCast, let other, let firstCounts = castDigits(text), let retryCounts = castDigits(other) {
                castChanged = firstCounts != retryCounts
            }
            let critical = (isCast && (castChanged || WorkWording.has(uncertainCount, text))) || (isSize && other != nil)
            let why: String
            if critical { why = isSize ? "Check size order" : "Check cast-on counts" }
            else if let symbol { why = "Check “\(symbol)” against the PDF" }
            else if (isRow || isCast) && changed { why = "The scans disagree on a number" }
            else if isRow && line.confidence < 0.65 { why = "Unclear stitch instruction" }
            else { continue }
            output.append(ReadingCheck(page: page, line: index, bounds: line.bounds, original: text,
                                       other: other, reason: why, needsDecision: critical))
        }
        return output
    }

    // Measure distance in either direction from the paper tone, so white and dark
    // lettering on the same tinted page survive together. Never use this for chart colours.
    static func contrast(_ image: ChartRaster) -> [UInt8]? {
        guard image.valid else { return nil }
        var values = [UInt8](repeating: 0, count: image.width * image.height)
        var histogram = [Int](repeating: 0, count: 256)
        for i in values.indices {
            let j = i * 4
            let gray = (Int(image.rgba[j])*3 + Int(image.rgba[j+1])*6 + Int(image.rgba[j+2])) / 10
            values[i] = UInt8(gray)
            histogram[gray] += 1
        }
        guard let tone = histogram.indices.max(by: { histogram[$0] < histogram[$1] }),
              histogram[tone] >= values.count / 8 else { return nil }
        for i in values.indices { values[i] = abs(Int(values[i])-tone) > 17 ? 0 : 255 }
        return values
    }

    // Use only for grid geometry when ordinary rendering finds no panel.
    // This turns very light ruling on almost-white paper into visible lines.
    static func paleGridMask(_ input: ChartRaster) -> ChartRaster? {
        guard input.valid else { return nil }
        var mask = input
        for i in stride(from: 0, to: mask.rgba.count, by: 4) {
            let level = Int(input.rgba[i])*3 + Int(input.rgba[i+1])*6 + Int(input.rgba[i+2])
            let ink: UInt8 = level < 2500 ? 0 : 255
            mask.rgba[i] = ink
            mask.rgba[i+1] = ink
            mask.rgba[i+2] = ink
        }
        return mask
    }

    static func needsGridRetry(text: String, current: [DetectedGrid]) -> Bool {
        let hints = text.components(separatedBy: .newlines).filter {
            $0.count <= 140 && WorkWording.has(#"\b(?:chart|diagram)\b"#, $0)
        }
        let large = current.filter { $0.rows >= 6 && $0.columns >= 6 }
        return !hints.isEmpty && large.count < min(3, hints.count)
    }

    static func extraGrids(_ candidates: [DetectedGrid], beside current: [DetectedGrid]) -> [DetectedGrid] {
        var accepted = [DetectedGrid]()
        for grid in candidates where grid.rows >= 6 && grid.columns >= 6 {
            let a = grid.crop
            guard a.width * a.height >= 0.02 else { continue }
            let occupied = (current + accepted).contains { other in
                let b = other.crop
                let w = min(a.left+a.width, b.left+b.width) - max(a.left,b.left)
                let h = min(a.top+a.height, b.top+b.height) - max(a.top,b.top)
                return max(0,w) * max(0,h) > 0.15 * min(a.width*a.height, b.width*b.height)
            }
            if !occupied { accepted.append(grid) }
        }
        return accepted
    }
}

// Compare only an explicit, adjacent start, operation and result. No assumptions about
// each edge, partial repeats, concurrent shaping or the number of stitches in a chart.
enum StitchBalance {
    static func discrepancy(_ text: String) -> String? {
        let start = #"(?:^|[.!?]\s+|\n)\s*(?:cast on|co|start with|you have|there are)\s+(\d{1,5})\s+(?:sts?|stitches)\.?\s+"#
        let change = #"(increase|decrease|inc|dec)\s+(\d{1,4})\s+(?:sts?|stitches)(?:\s+every\s+(?:\d+(?:st|nd|rd|th)?|other|second)\s+(?:row|round))?\s+(?:a total of\s+)?(\d{1,4})\s+times\.\s+"#
        let end = #"(?:you (?:now have|should (?:now )?have)|there are now)\s+(\d{1,5})\s+(?:sts?|stitches)\b"#
        guard let m = WorkWording.groups(start + change + end, text),
              let a = Int(m[1]), let amount = Int(m[3]), let repeats = Int(m[4]), let reported = Int(m[5]),
              a > 0, amount > 0, repeats > 0 else { return nil }
        let result = a + (m[2].lowercased().hasPrefix("inc") ? 1 : -1) * amount * repeats
        guard result != reported else { return nil }
        return "Shaping gives \(result) stitches but the text says \(reported). Check the source before continuing."
    }
}
