import Foundation

/// Keeps pattern stages together across pages. Headings are labels, never tasks.
enum GuideBuilder {
    static let version = 3
    struct Draft {
        var steps: [GuideStep]
        var warnings: [String]
        var reference: String
    }

    static func build(pages: [PatternPage]) -> Draft {
        var steps: [GuideStep] = []
        var warnings = [
            "Check size alternatives, repeats, charts and simultaneous shaping against the pattern. No missing instructions or stitch counts have been invented."
        ]
        if pages.contains(where: \.usedOCR) {
            warnings.append("OCR was used. Check numbers, abbreviations, symbols and column order.")
        }
        let linesByPage = pages.map {
            $0.text.replacingOccurrences(of: "\r", with: "").components(separatedBy: "\n").map {
                $0.trimmingCharacters(in: .whitespaces)
            }
        }
        var margins: [String: Set<Int>] = [:]
        for (index, lines) in linesByPage.enumerated() {
            let nonempty = lines.filter { !$0.isEmpty }
            for line in Array(nonempty.prefix(2)) + Array(nonempty.suffix(2))
            where !instruction(line) && !sectionHeading(line) {
                margins[line, default: []].insert(index)
            }
        }
        let repeated = Set(margins.filter { $0.value.count > 1 }.map(\.key))
        var reference: [String] = []
        var section = ""
        var buffer: [String] = []
        var sourcePages: [Int] = []
        var referenceMode = false
        var actionable = false
        func flush() {
            if actionable && !buffer.isEmpty {
                var text = ""
                for line in buffer {
                    if line.isEmpty {
                        if !text.hasSuffix("\n\n") { text += "\n\n" }
                    } else if text.isEmpty || text.hasSuffix("\n") {
                        text += line
                    } else {
                        text += (instruction(line) ? "\n" : " ") + line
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
            } else {
                if !section.isEmpty { reference.append(section) }
                reference.append(contentsOf: buffer)
            }
            buffer = []
            sourcePages = []
            actionable = false
        }
        for (index, page) in pages.enumerated() {
            if page.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                warnings.append("Page \(page.number) has no readable text. Open the PDF to check for a chart.")
            }
            for line in linesByPage[index] {
                if line.isEmpty {
                    if !buffer.isEmpty && buffer.last != "" { buffer.append("") }
                    continue
                }
                if matches(line, #"(?i)^(?:page\s*)?\d+(?:\s*(?:of|/)\s*\d+)?$"#) || repeated.contains(line) {
                    continue
                }
                if referenceHeading(line)
                    || matches(line, #"(?i)^(?:charts?|diagrams?|chart key|legend|symbols?)\s*:?\s*$"#)
                    || matches(line, #"(?i)^(?:chart|diagram)\s+[A-Z0-9]{1,3}(?:\s*[-:–—].*)?$"#)
                {
                    flush()
                    section = ""
                    reference.append(line)
                    referenceMode = true
                    continue
                }
                if sectionHeading(line) || otherHeading(line) {
                    flush()
                    section =
                        matches(line, #"(?i)^(?:instructions|pattern|directions)\s*:?$"#)
                        ? "" : line.trimmingCharacters(in: CharacterSet(charactersIn: ":"))
                    referenceMode = false
                    continue
                }
                if referenceMode {
                    if matches(line, #"(?i)^(?:cast\s+on\s+\d|co\s+\d|(?:row|round|rnd\.?)\s+1\s*[:(])"#) {
                        referenceMode = false
                        section = ""
                    } else {
                        reference.append(line)
                        continue
                    }
                }
                if section.isEmpty && actionable
                    && matches(line, #"(?i)^(?:cast on|bind off|cast off|pick up|sew|weave in|block|fasten off)\b"#)
                {
                    flush()
                }
                if section.isEmpty && buffer.isEmpty && !instruction(line) {
                    reference.append(line)
                    continue
                }
                actionable = actionable || instruction(line)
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
        return Draft(steps: steps, warnings: warnings, reference: reference.joined(separator: "\n"))
    }

    private static func matches(_ text: String, _ regex: String) -> Bool {
        text.range(of: regex, options: .regularExpression) != nil
    }
    private static func referenceHeading(_ text: String) -> Bool {
        matches(
            text,
            #"(?i)^(?:materials|yarn|needles|notions|gauge|tension|sizes?|sizing|measurements|finished measurements|abbreviations|notes|pattern notes|techniques)\s*:?$"#
        )
    }
    private static func sectionHeading(_ text: String) -> Bool {
        text.count < 90
            && matches(
                text,
                #"(?i)^(?:(?:left|right|upper|lower)\s+)?(?:neck(?:band|line)?\s+(?:ribbing|rib|edging|shaping)|(?:hem|collar|cuff|waist|sleeve|body)\s+ribbing|(?:round|circular|stranded|colo[u]?rwork|raglan)\s+yoke|(?:short|turning)\s+rows|(?:yoke|body|sleeve)\s+(?:shaping|increases|decreases|separation)|colo[u]?rwork(?:\s+(?:section|pattern))?|lace(?: pattern)?|[a-z]+(?: [a-z]+){0,3} (?:edge|border|motif)(?: pattern)?|(?:front|back)\s+panels?|instructions|pattern|directions|body|back|front|sleeves?|cuffs?|ribbing|hem|yoke|raglan|neck(?:band|line)?|collar|button\s*band|pockets?|crown|brim|heel|toe|gusset|foot|leg|finishing|assembly|blocking|cast[ -]on|bind[ -]off|shoulders?|armholes?|(?:neck|shoulder|armhole|waist|crown) shaping)\s*(?:\([^\n]*\))?\s*:?$"#
            )
    }
    private static func otherHeading(_ text: String) -> Bool {
        text.count <= 64 && text.split(separator: " ").count >= 2 && text == text.uppercased()
            && text.rangeOfCharacter(from: .letters) != nil && text.rangeOfCharacter(from: .decimalDigits) == nil
            && !instruction(text) && !text.hasSuffix(".")
    }
    private static func instruction(_ text: String) -> Bool {
        matches(
            text,
            #"(?i)^(?:\d+[.)]\s*)?(?:then\b|(?:from|on|starting (?:on|with)) (?:the )?(?:next )?(?:row|round)\b|follow\b|read\b|start\b|shape\b|make\b|cut\b|finish\b|use\b|rows?\s+\d|rounds?\s+\d|rnds?\.?\s+\d|cast\s+on\b|co\s+\d|bind\s+off\b|cast\s+off\b|repeat\b|rep\b|next\s+(?:row|round)\b|work\b|continue\b|cont\b|increase\b|decrease\b|inc\b|dec\b|join\b|pick\s+up\b|sew\b|weave\b|block\b|fasten\b|knit\b|purl\b|k\d|p\d|using\b|with\b|begin\b|place\b|slip\b|divide\b|separate\b|transfer\b|change\b|switch\b|turn\b|at the same time\b)"#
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
