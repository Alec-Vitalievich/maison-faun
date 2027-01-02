import Foundation

/// Turns knitting shorthand into words a voice can read.
enum SpokenRow {
    // Longer abbreviations come first, so "k2tog" isn't read as "knit 2".
    private static let words: [(String, String)] = [
        (#"([kp])\s?(\d+)\s?tog"#, "$1 $2 together"),
        (#"st\.?\s?st"#, "stockinette stitch"),
        (#"sl\.?\s?(\d+)"#, "slip $1"),
        (#"sl"#, "slip"),
        (#"ssk"#, "slip, slip, knit"),
        (#"ssp"#, "slip, slip, purl"),
        (#"sk2po?"#, "slip 1, knit 2 together, pass slipped stitch over"),
        (#"skpo?"#, "slip 1, knit 1, pass slipped stitch over"),
        (#"psso"#, "pass slipped stitch over"),
        (#"cdd"#, "centre double decrease"),
        (#"kfb"#, "knit front and back"),
        (#"pfb"#, "purl front and back"),
        (#"m1l"#, "make 1 left"),
        (#"m1r"#, "make 1 right"),
        (#"m1p"#, "make 1 purl"),
        (#"m1"#, "make 1"),
        (#"c(\d+)f"#, "cable $1 front"),
        (#"c(\d+)b"#, "cable $1 back"),
        (#"yo"#, "yarn over"),
        (#"pm"#, "place marker"),
        (#"sm"#, "slip marker"),
        (#"tbl"#, "through the back loop"),
        (#"wyif"#, "with yarn in front"),
        (#"wyib"#, "with yarn in back"),
        (#"rs"#, "right side"),
        (#"ws"#, "wrong side"),
        (#"mc"#, "main colour"),
        (#"cc"#, "contrast colour"),
        (#"sts"#, "stitches"),
        (#"st"#, "stitch"),
        (#"rnds"#, "rounds"),
        (#"rnd"#, "round"),
        (#"rep"#, "repeat"),
        (#"rem"#, "remaining"),
        (#"beg"#, "beginning"),
        (#"inc"#, "increase"),
        (#"dec"#, "decrease"),
        (#"tog"#, "together"),
    ]

    static func words(_ text: String) -> String {
        var line = text
        func swap(_ pattern: String, _ with: String) {
            line = line.replacingOccurrences(of: pattern, with: with, options: [.regularExpression, .caseInsensitive])
        }
        // "k2p2" and "k1,yo" are read stitch by stitch.
        swap(#"(?<![a-z])([kp]\d+)(?=[kp]\d)"#, "$1, ")
        swap(#"(?<![a-z\d])(\d{1,2})\s?[x×]\s?(\d{1,2})(?![\d])"#, "$1 by $2")
        for (short, long) in words { swap(#"(?<![a-z\d])"# + short + #"(?:\.(?=[,;:]))?(?=[\s,;:.)\]*]|$)"#, long) }
        // A lone K or P may be a size or a chart, so it needs a stitch count or a direction after it.
        swap(#"(?<![a-z\d])k\s?(?=\d)"#, "knit ")
        swap(#"(?<![a-z\d])p\s?(?=\d)"#, "purl ")
        swap(#"(?<![a-z\d])k(?=\s+(?:to|across|all|the|every|each|until|even|together)\b)"#, "knit")
        swap(#"(?<![a-z\d])p(?=\s+(?:to|across|all|the|every|each|until|even|together)\b)"#, "purl")
        swap(#"\s*[x×]\s?(\d{1,3})(?!\d)"#, ", $1 times")
        swap(#"\*+"#, " star ")
        swap(#"\s*[(\[\])]\s*"#, ", ")
        swap(#"(\d)\s*[-–—]\s*(\d)"#, "$1 to $2")
        swap(#"\s+"#, " ")
        swap(#"(?:\s*,)+\s*(?=[.;:,]|$)"#, "")
        swap(#"\s+([,;:.])"#, "$1")
        swap(#"(?:,\s*){2,}"#, ", ")
        return line.trimmingCharacters(in: CharacterSet(charactersIn: " ,"))
    }
}

extension KnittingProject {
    /// What to say for the row on the needles. After each tap, wording that covers the whole section isn't repeated.
    func spokenRow(afterTap: Bool = false) -> String? {
        guard let guide = pattern, let step = guide.active else { return nil }
        if let cast = step.castOn {
            guard let target = cast.target ?? guide.sizing?.castTarget(step) else {
                return SpokenRow.words(guide.wording(step.instruction))
            }
            return "Cast on \(target) stitches. You have \(cast.count)."
        }
        if sectionAtEnd {
            let next = nextSection.map { " Next: " + SpokenRow.words(guide.wording($0.title)) + "." } ?? ""
            return "Stop here. This section is done." + next
        }
        let progress = step.repeatProgress(in: charts ?? [])
        let chart = step.displayChart(in: charts ?? [])
        let row = progress?.row ?? guideRow ?? 1
        var place = "\(chart?.direction == .round ? "Round" : "Row") \(row)."
        if let progress, progress.total != 1, !afterTap || progress.row == 1 { place = "\(progress.title). " + place }
        let text = guide.wording(step.instruction).trimmingCharacters(in: .whitespacesAndNewlines)
        if let line = PatternPlan.rowText(text, row: row) ?? chart?.writtenRow {
            return place + " " + SpokenRow.words(line)
        }
        if let chart { return place + " Follow the chart from " + (chart.rightToLeft ? "right to left." : "left to right.") }
        if PatternPlan.hasLabels(text) { return place + " Check the full instructions." }
        return afterTap || text.isEmpty ? place : place + " " + SpokenRow.words(text)
    }
}
