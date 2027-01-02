import Foundation

/// Keeps pattern stages together across pages. Headings are labels, never tasks.
enum GuideBuilder {
    static let version = 7
    struct Draft {
        var steps: [GuideStep]
        var warnings: [String]
        var reference: String
        /// Wording left out of the guide that still reads like something to knit.
        var skipped: [SkippedLine] = []
        /// Steps read from the notes printed with a chart, rather than from the instructions.
        var chartNotes: Set<UUID> = []
    }
    struct SkippedLine: Identifiable, Equatable {
        var id = UUID()
        var page: Int
        var text: String
    }
    private enum Reference { case none, info, gauge, chart }

    static func build(pages: [PatternPage]) -> Draft {
        var steps: [GuideStep] = []
        var warnings = [
            "Check size alternatives, repeats, charts and simultaneous shaping against the pattern. No missing instructions or stitch counts have been invented."
        ]
        if pages.contains(where: \.usedOCR) {
            warnings.append("OCR was used. Check numbers, abbreviations, symbols and column order.")
        }
        let linesByPage = pages.map {
            $0.text.replacingOccurrences(of: "\r\n", with: "\n")
                .replacingOccurrences(of: "\r", with: "\n")
                .replacingOccurrences(of: "\u{200B}", with: "").components(separatedBy: "\n").map {
                $0.trimmingCharacters(in: .whitespaces)
            }
        }
        var margins: [String: Set<Int>] = [:]
        for (index, lines) in linesByPage.enumerated() {
            let nonempty = lines.filter { !$0.isEmpty }
            for line in Array(nonempty.prefix(2)) + Array(nonempty.suffix(2))
            where !works(line) && !sectionHeading(line) {
                margins[line, default: []].insert(index)
            }
        }
        let repeated = Set(margins.filter { $0.value.count > 1 }.map(\.key))
        var reference: [String] = []
        var section = ""
        var buffer: [String] = []
        var sourcePages: [Int] = []
        var referenceMode = Reference.none
        var caption = ""
        var fromCaption = false
        var actionable = false
        var skipped: [SkippedLine] = []
        var chartNotes: Set<UUID> = []
        func refer(_ line: String, page: Int) {
            let wrapped = wraps(line, after: reference.last ?? "")
            reference.append(line)
            if wrapped { return }
            if WorkWording.isFabricWork(line)
                || instruction(line) && !WorkWording.isGauge(line) && WorkWording.lengthGoal(line) != nil
            {
                skipped.append(SkippedLine(page: page, text: line))
            }
        }
        func flush() {
            if actionable && !buffer.isEmpty {
                var text = ""
                for line in buffer {
                    if line.isEmpty {
                        if !text.hasSuffix("\n\n") { text += "\n\n" }
                    } else if text.isEmpty || text.hasSuffix("\n") {
                        text += line
                    } else {
                        text += (startsLine(line, after: text) ? "\n" : " ") + line
                    }
                }
                let label = section.isEmpty ? actionTitle(buffer.first ?? "") : section
                let words = label.split(whereSeparator: \.isWhitespace).prefix(8).joined(separator: " ")
                var step = GuideStep(
                    title: String((words == words.uppercased() ? words.capitalized : words).prefix(64)),
                    instruction: text.trimmingCharacters(in: .whitespacesAndNewlines),
                    pageNumber: sourcePages.first ?? 1)
                step.sourcePages = sourcePages
                steps.append(step)
                if fromCaption { chartNotes.insert(step.id) }
            } else {
                if !section.isEmpty { reference.append(section) }
                for line in buffer { refer(line, page: sourcePages.first ?? 1) }
            }
            fromCaption = false
            buffer = []
            sourcePages = []
            actionable = false
        }
        for (index, page) in pages.enumerated() {
            if page.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                warnings.append("Page \(page.number) has no readable text. Open the PDF to check for a chart.")
            }
            let printed = linesByPage[index].indices.filter { !linesByPage[index][$0].isEmpty }
            let edges = Set(printed.prefix(2) + printed.suffix(2))
            for (position, line) in linesByPage[index].enumerated() {
                // A sentence often runs on over the page. The gap at the foot of the page is not a new paragraph.
                if sourcePages.last == page.number - 1, buffer.last == "",
                    line.first?.isLowercase == true || line.first?.isNumber == true || line.hasPrefix("("),
                    let before = buffer.last(where: { !$0.isEmpty }), !matches(before, #"[.!?:;*^]$"#)
                {
                    while buffer.last == "" { buffer.removeLast() }
                }
                if line.isEmpty {
                    if !buffer.isEmpty && buffer.last != "" { buffer.append("") }
                    continue
                }
                if matches(line, #"(?i)^(?:page\s*)?\d+(?:\s*(?:of|/)\s*\d+)?$"#) || (edges.contains(position) && repeated.contains(line) && !stageHeading(line) && !otherHeading(line) && !boundary(line)) {
                    continue
                }
                let chartCaption = matches(line, #"(?i)^(?:chart|diagram)\s+[A-Z0-9]{1,3}(?:\s*[-:–—].*)?$"#)
                if referenceHeading(line) || chartCaption
                    || matches(line, #"(?i)^(?:charts?|diagrams?|chart key|legend|symbols?|key)\s*:?\s*$"#)
                {
                    flush()
                    section = ""
                    reference.append(line)
                    if chartCaption {
                        caption = line
                        referenceMode = .chart
                        // "Chart A: work 9 times" is a caption and an instruction at once.
                        if WorkWording.repeats(line) != nil {
                            section = String(line.prefix { !":–—-".contains($0) }).trimmingCharacters(in: .whitespaces)
                            buffer = [line]
                            sourcePages = [page.number]
                            actionable = true
                            fromCaption = true
                            flush()
                            section = ""
                        }
                    } else if matches(line, #"(?i)^(?:gauge|tension)"#) {
                        referenceMode = .gauge
                    } else if referenceHeading(line) {
                        referenceMode = .info
                    } else if referenceMode != .chart {
                        caption = ""
                        referenceMode = .chart
                    }
                    continue
                }
                if sectionHeading(line) || otherHeading(line) || stageHeading(line) {
                    flush()
                    section =
                        matches(line, #"(?i)^(?:instructions|pattern|directions)\s*:?$"#)
                        ? ""
                        : line.trimmingCharacters(in: CharacterSet(charactersIn: ": "))
                            .replacingOccurrences(of: #"(?i)(?<=\S)\s+instructions$"#, with: "", options: .regularExpression)
                    referenceMode = .none
                    continue
                }
                if referenceMode != .none {
                    if PatternPlan.writtenRow(line) != nil || matches(line, #"(?i)^(?:cast\s+on\s+\d|co\s+\d|(?:row|round|rnd\.?)\s+1\s*[:(])"#)
                        || resumes(line, after: referenceMode)
                    {
                        // "Work the chart 9 times" under a caption belongs to that chart.
                        fromCaption =
                            referenceMode == .chart && !caption.isEmpty && !WorkWording.isFabricWork(line)
                            && WorkWording.repeats(line) != nil
                        section = fromCaption ? caption : ""
                        referenceMode = .none
                    } else {
                        refer(line, page: page.number)
                        continue
                    }
                }
                if section.isEmpty && actionable
                    && matches(line, #"(?i)^(?:cast on|bind off|cast off|pick up|sew|weave in|block|fasten off)\b"#)
                {
                    flush()
                }
                if fromCaption && !buffer.isEmpty && works(line) && WorkWording.repeats(line) == nil {
                    flush()
                    section = ""
                }
                if section.isEmpty && buffer.isEmpty
                    && (!works(line) || wraps(line, after: reference.last ?? "") && !WorkWording.isFabricWork(line))
                {
                    refer(line, page: page.number)
                    continue
                }
                actionable = actionable || works(line)
                buffer.append(line)
                if !sourcePages.contains(page.number) { sourcePages.append(page.number) }
            }
            if matches(page.text, #"(?i)\b(chart|diagram|at the same time|simultaneously)\b"#) {
                warnings.append("Page \(page.number): use the source for charts or simultaneous instructions.")
            }
        }
        flush()
        if steps.isEmpty {
            warnings.append(
                "No clear instructions were identified. All remaining text is under Pattern reference; use the PDF to add stages manually."
            )
        }
        return Draft(steps: steps, warnings: warnings, reference: reference.joined(separator: "\n"), skipped: skipped, chartNotes: chartNotes)
    }

    private static func matches(_ text: String, _ regex: String) -> Bool {
        text.range(of: regex, options: .regularExpression) != nil
    }
    private static func boundary(_ line: String) -> Bool {
        PatternPlan.writtenRow(line) != nil ||
            matches(line, #"(?i)^(?:\*?\s*(?:rs|ws)(?:\s+row)?\s*:|(?:sizes?\s+)?[0-9]?x{0,6}[sml]\s*[-–—]\s*[0-9]?x{0,6}[sml]\s*:|\{?\w+\s+instructions:|after (?:the )?repeat\b|now (?:you|the)\b|you should now\b|stop when\b)"#)
    }
    private static func works(_ text: String) -> Bool { boundary(text) || instruction(text) || WorkWording.isFabricWork(text) }

    /// A full line of prose that runs on: "First, a high collar is worked. The / work is then continued".
    private static func wraps(_ line: String, after previous: String) -> Bool {
        previous.count >= 60 && line.first?.isLowercase == true && !matches(previous, #"[.!?:;]$"#)
    }

    /// A wrapped line such as "until / work measures 20 cm" stays with the line above.
    private static func startsLine(_ line: String, after text: String) -> Bool {
        if boundary(line) || matches(line, #"(?i)^(?:on the \d+(?:th|st|nd|rd) row|knit \d+ more rows?)\b"#) { return true }
        if let last = text.components(separatedBy: "\n").last, PatternPlan.writtenRow(last) != nil {
            if matches(line, #"(?i)^(?:repeat|rep)\s+(?:the |these |last |previous )?(?:\d+\s+)?(?:rows?|rounds?|rnds?)\b|^(?:cast|bind)\s+off\b"#) { return true }
            if matches(last, #"[,;:\-–]$"#) || line.first?.isLowercase == true && !matches(last, #"[.!?]$"#) { return false }
        }
        guard works(line), !wraps(line, after: text.components(separatedBy: "\n").last ?? "") else { return false }
        if matches(line, #"(?i)^(?:rows?|rounds?|rnds?)\.?\s*\d"#) || matches(line, #"^\d+[.)]\s"#) { return true }
        return !matches(text, #"(?i)(?:\b(?:until|the|for|and|in|to|of|a|with|on|by|from|or|your|each|every)|[,-])$"#)
    }

    /// Reference pages often run straight into the next thing to knit, without a heading of its own.
    private static func resumes(_ line: String, after mode: Reference) -> Bool {
        switch mode {
        case .none, .gauge: return false
        case .info:
            return matches(line, #"(?i)^(?:work|continue|knit|change|using|with|join|begin)\b"#)
                && WorkWording.isFabricWork(line) && WorkWording.lengthGoal(line) != nil
        case .chart:
            return WorkWording.isFabricWork(line)
                || matches(line, #"(?i)^(?:work|follow|repeat|rep|begin|start|continue|knit)\b"#)
                    && WorkWording.repeats(line) != nil
                || matches(
                    line,
                    #"(?i)^(?:bind off|cast off|pick up|change to|switch to|divide|separate|join|next (?:row|round|rnd))\b"#)
        }
    }
    private static func referenceHeading(_ text: String) -> Bool {
        matches(
            text,
            #"(?i)^(?:about (?:the )?(?:increases|decreases|increasing|decreasing|stitches|techniques|sizing|sizes|pattern|yarn|charts?)\b[^.:]{0,50}|materials|yarn|needles|notions|gauge|tension|sizes?|sizing|measurements|finished measurements|abbreviations|notes|pattern notes|techniques)\s*:?$"#
        )
    }
    private static func sectionHeading(_ text: String) -> Bool {
        text.count < 90
            && matches(
                text,
                #"(?i)^(?:(?:left|right|upper|lower)\s+)?(?:neck(?:band|line)?\s+(?:ribbing|rib|edging|shaping)|(?:hem|collar|cuff|waist|sleeve|body)\s+ribbing|(?:round|circular|stranded|colo[u]?rwork|raglan)\s+yoke|(?:short|turning)\s+rows|(?:yoke|body|sleeve)\s+(?:shaping|increases|decreases|separation)|colo[u]?rwork(?:\s+(?:section|pattern))?|lace(?: pattern)?|[a-z]+(?: [a-z]+){0,3} (?:edge|border|motif)(?: pattern)?|(?:front|back)\s+panels?|instructions|pattern|directions|body|back|front|sleeves?|cuffs?|ribbing|hem|poncho|shawl|scarf|cowl|hat|mittens?|socks?|blanket|sweater|cardigan|vest|hood|thumbs?|edging|fringes?|tassels?|yoke|raglan|neck(?:band|line)?|collar|button\s*band|pockets?|crown|brim|heel|toe|gusset|foot|leg|finishing|assembly|blocking|cast[ -]on|bind[ -]off|shoulders?|armholes?|(?:neck|shoulder|armhole|waist|crown) shaping)\s*(?:\([^\n]*\))?\s*:?$"#
            )
    }
    private static func otherHeading(_ text: String) -> Bool {
        text.count <= 64 && text.split(separator: " ").count >= 2 && text == text.uppercased()
            && text.rangeOfCharacter(from: .letters) != nil && text.rangeOfCharacter(from: .decimalDigits) == nil
            && !instruction(text) && !text.hasSuffix(".")
            // "ALL INCREASES ARE ON THE LEFT" is a note about the rows below it.
            && !matches(text, #"(?i)\b(?:is|are|will|must|should|you|do not|don['’]t)\b"#)
    }
    /// "Cap Sleeve Instructions:" or "Joining in the Round:". Every main word has a capital, and one names a stage.
    private static func stageHeading(_ text: String) -> Bool {
        guard text.count <= 64, text.hasSuffix(":"),
            matches(text, #"^[A-Z][A-Za-z'’-]*(?:\s+(?:(?:&|/)|[A-Z][A-Za-z'’-]*|and|or|the|a|an|in|on|of|for|to|with|at|from|into))+\s*:$"#),
            !matches(text, #"(?i)\b(?:abbreviations?|guide|key|notes?|materials|gauge|tension|sizes?|sizing|measurements?|needles?|yarns?|charts?|diagrams?|legend|video|techniques?|tips?|glossary|(?:right|wrong)\s+side|rows?|rnds?)\b"#)
        else { return false }
        return matches(
            text,
            #"(?i)\b(?:instructions|sleeves?|cuffs?|body|back|front|panels?|collar|neck\w*|yoke|raglan|shoulders?|armholes?|underarms?|waist|hips?|bust|hem|edges?|edging|borders?|button\s*bands?|button\s*holes?|pockets?|hood|thumbs?|heel|toe|gusset|foot|leg|crown|brim|straps?|shaping|joining|(?:in )?the round|short\s+rows?|ribbing|lace|crochet|finishing|blocking|assembly)\b"#
        )
    }
    private static func instruction(_ text: String) -> Bool {
        matches(
            text,
            #"(?i)^(?:\d+[.)]\s*)?(?:(?:now|gently|lightly|loosely|carefully)\s+(?=(?:knit|purl|work|continue|repeat|block|sew|weave|place|join|cast|bind|pick|turn|begin|start)\b))?(?:then\b|(?:from|on|starting (?:on|with)) (?:the )?(?:next )?(?:row|round)\b|follow\b|read\b|start\b|shape\b|make\b|cut\b|finish\b|use\b|rows?\s+\d|rounds?\s+\d|rnds?\.?\s+\d|cast\s+on\b|co\s+\d|bind\s+off\b|cast\s+off\b|repeat\b|rep\b|next\s+(?:row|round)\b|work\b|continue\b|cont\b|increase\b|decrease\b|inc\b|dec\b|join\b|pick\s+up\b|sew\b|weave\b|block\b|fasten\b|knit\b|purl\b|k\d|p\d|using\b|with\b|begin\b|place\b|slip\b|divide\b|separate\b|transfer\b|change\b|switch\b|turn\b|at the same time\b)"#
        )
    }
    private static func actionTitle(_ line: String) -> String {
        let titles = [
            ("cast on", "Cast on"), ("co ", "Cast on"), ("bind off", "Bind off"), ("cast off", "Bind off"),
            ("pick up", "Pick up stitches"), ("sew", "Assembly"), ("weave", "Weave in ends"),
            ("block", "Block your project"),
        ]
        for (prefix, title) in titles where line.lowercased().hasPrefix(prefix) { return title }
        return "Work the pattern"
    }
}
