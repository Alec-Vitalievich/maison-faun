import XCTest
#if SWIFT_PACKAGE
@testable import PurlBloomCore
#else
@testable import PurlBloom
#endif

/// Patterns worded the way designers write them, from feedback on 2.6.
final class PatternWordingTests: XCTestCase {
    let a = KnittingChart(name: "Chart A", rows: 8, columns: 12)
    let b = KnittingChart(name: "Chart B", rows: 6, columns: 12)

    private func guide(_ text: String, charts: [KnittingChart]? = nil) -> GuideBuilder.Draft {
        PatternPlan.make(pages: [PatternPage(number: 1, text: text, usedOCR: false)], charts: charts ?? [a, b])
    }

    func testRibbingAfterAChartIsItsOwnSection() {
        let steps = guide("BODY\nCast on 96 sts.\nWork 20 cm in 2x2 rib.\nChange to 4 mm needles.\nWork Chart A 2x.\nWork 2x2 ribbing for 20 cm.\nWork Chart B once.\nBind off.").steps
        XCTAssertEqual(steps.map(\.title), ["Cast on", "Body · 2×2 ribbing", "Chart A", "2×2 ribbing", "Chart B", "Bind off"])
        XCTAssertEqual(steps.map(\.chartID), [nil, nil, a.id, nil, b.id, nil])
        XCTAssertEqual(steps[2].instruction, "Change to 4 mm needles.\nWork Chart A 2x.")
        XCTAssertEqual(steps[2].chartPasses, 2)
        XCTAssertEqual(WorkWording.lengthGoal(steps[3].instruction), "20 cm")
        XCTAssertNil(steps[3].rowGoal)
    }

    func testRibbingIsKeptHoweverTheSentenceStarts() {
        for line in [
            "The body is worked in 2x2 rib until it measures 20 cm.", "2x2 ribbing for 20 cm", "Ribbing: K2, P2 for 20 cm.",
            "Work in 2 x 2 rib for 20 cm.", "With smaller needles, work 2×2 rib until\nwork measures 20 cm.",
            "Rib (k2, p2) for 20 cm / 8 in.", "K2, p2 around for 20 cm.", "Work 2x2 rib for 20 cm (= 56 rounds).",
        ] {
            for start in ["", "CUFF DETAILS\n", "BODY\nCast on 96 sts.\n", "CHART B\n", "NOTES\nThe body is seamless.\nCast on 96 sts.\n"] {
                let steps = guide(start + line + "\nFollow Chart A 9 times.").steps
                let rib = steps.filter { WorkWording.lengthGoal($0.instruction) == "20 cm" }
                XCTAssertEqual(rib.count, 1, start + line)
                XCTAssertNil(rib.first?.chartID, start + line)
                XCTAssertNil(rib.first?.castOn, start + line)
                XCTAssertEqual(steps.first { $0.chartID == a.id }?.chartPasses, 9, start + line)
            }
        }
    }

    func testTwoStagesInOneSentence() {
        let steps = guide("YOKE\nRepeat Chart A nine times, then work 2x2 rib for 20 cm.\nWork Chart B (x2) and then knit 3 rounds.").steps
        XCTAssertEqual(steps.map(\.chartID), [a.id, nil, b.id, nil])
        XCTAssertEqual(steps.compactMap(\.chartPasses), [9, 2])
        XCTAssertEqual(steps.last?.rowGoal, 3)
        let rows = guide("BODY\nRow 1: K2, then knit to the end.\nRow 2: Purl.", charts: []).steps
        XCTAssertEqual(rows.count, 1)
    }

    func testRepeatCounts() {
        let cases: [(String, Int?)] = [
            ("Work Chart A 9 times.", 9), ("Repeat the chart nine times.", 9), ("Work Chart A 2x.", 2),
            ("Work Chart A x2.", 2), ("Chart A (×9)", 9), ("Work Chart A a total of 9 times.", 9),
            ("Work Chart A once, then repeat it 2 more times.", 3), ("Work Chart A. Repeat 8 more times.", 9),
            ("Repeat Chart A 2 more times.", 2), ("Chart A is worked 9 times in height.", 9),
            ("Work 9 vertical repeats of Chart A.", 9), ("Work Chart A 8 times around.", nil),
            ("Work Chart A.", nil), ("Work Chart A in 2 x 2 rib.", nil), ("Work the 12-stitch chart to end.", nil),
            ("Work Chart A 2 (2, 3) times.", nil), ("Work rows 1–8 of Chart A 9 times.", 9),
            ("Chart A. *K2, p2; repeat from * 5 times.", nil),
        ]
        for (text, count) in cases { XCTAssertEqual(WorkWording.repeats(text), count, text) }
    }

    func testWrittenRowsRepeatAndThenStop() throws {
        let step = try XCTUnwrap(guide("BRIM\nRow 1: Knit.\nRow 2: Purl.\nRepeat rows 1 and 2 9 times.", charts: []).steps.first)
        XCTAssertEqual(step.rowGoal, 18)
        XCTAssertEqual(step.rowRepeat, RowRepeat(first: 1, last: 2))
        var p = KnittingProject(name: "Hat")
        p.pattern = PatternGuide(filename: "k.pdf", displayName: "Hat", pages: [], steps: [step], warnings: [])
        var d = AppData(projects: [p])
        for _ in 0..<4 { try d.workRow(projectID: p.id, stepID: step.id, delta: 1) }
        XCTAssertEqual(d.projects[0].liveRow, "Repeat 3 of 9, row 1 · Knit.")
        XCTAssertEqual(d.projects[0].pattern?.active?.repeatProgress(in: [])?.detail, "2 done, 7 to go")
        for _ in 0..<30 { try d.workRow(projectID: p.id, stepID: step.id, delta: 1) }
        XCTAssertEqual(d.projects[0].pattern?.active?.rowsWorked, 18)
        XCTAssertEqual(d.projects[0].liveRow, "All 9 repeats done · Open guide to continue")
        XCTAssertEqual(d.projects[0].pattern?.active?.repeatProgress(in: [])?.row, 2)
        try d.validate()
    }

    func testPartOfTheRowsRepeats() throws {
        let step = try XCTUnwrap(guide("BRIM\nRow 1: Knit.\nRow 2: Purl.\nRow 3: Rib.\nRepeat the last two rows 5 more times.", charts: []).steps.first)
        XCTAssertEqual(step.rowRepeat, RowRepeat(first: 2, last: 3))
        XCTAssertEqual(step.rowGoal, 13)
        XCTAssertEqual((1...7).map { step.rowRepeat!.patternRow($0) }, [1, 2, 3, 2, 3, 2, 3])
        let open = try XCTUnwrap(guide("BRIM\nRow 1: K2, p2.\nRow 2: P2, k2.\nRepeat rows 1–2 until work measures 20 cm.", charts: []).steps.first)
        XCTAssertNil(open.rowGoal)
        XCTAssertEqual(open.rowRepeat?.patternRow(7), 1)
        XCTAssertEqual(WorkWording.lengthGoal(open.instruction), "20 cm")
    }

    func testChartUntilALengthKeepsRepeating() throws {
        let step = try XCTUnwrap(guide("BODY\nWork Chart A until the piece measures 30 cm.").steps.first)
        XCTAssertEqual(step.openEnded, true)
        XCTAssertNil(step.target(in: [a]))
        var worked = step
        worked.rowsWorked = 25
        XCTAssertEqual(worked.displayChart(in: [a])?.currentRow, 2)
        XCTAssertEqual(worked.repeatProgress(in: [a])?.title, "Repeat 4")
        worked.setRepeats(5)
        XCTAssertEqual(worked.target(in: [a]), 40)
    }

    func testChartProgressCountsRepeats() {
        var step = GuideStep(title: "Yoke", instruction: "", pageNumber: 1, chartID: a.id, chartPasses: 9)
        XCTAssertEqual(step.repeatProgress(in: [a]), RepeatProgress(row: 1, rows: 8, current: 1, completed: 0, total: 9))
        step.rowsWorked = 20
        XCTAssertEqual(step.repeatProgress(in: [a]), RepeatProgress(row: 5, rows: 8, current: 3, completed: 2, total: 9))
        step.rowsWorked = 72
        XCTAssertEqual(step.repeatProgress(in: [a]), RepeatProgress(row: 8, rows: 8, current: 9, completed: 9, total: 9))
        XCTAssertEqual(step.repeatProgress(in: [a])?.detail, "All 9 done")
        step.setRepeats(2)
        XCTAssertTrue(step.repeatProgress(in: [a])!.finished)
    }

    func testRepeatsFollowTheChosenSizeButKeepYourOwn() {
        let text = "BODY\nWork Chart A 2 (3, 4) times.\nWork 6 (8, 10) rounds in 2x2 rib.\nWork Chart B 5 (6, 7) times."
        var g = PatternGuide(filename: "k.pdf", displayName: "K", pages: [], steps: guide(text).steps, warnings: [])
        XCTAssertEqual(g.steps.first?.openEnded, true)
        g.steps[2].setRepeats(1)
        g.sizing = PatternSizing(order: "S, M, L", selection: "M")
        g.resize(from: nil)
        XCTAssertEqual(g.steps[0].chartPasses, 3)
        XCTAssertNil(g.steps[0].openEnded)
        XCTAssertEqual(g.steps[1].rowGoal, 8)
        XCTAssertEqual(g.steps[2].chartPasses, 1)
        let old = g.sizing
        g.sizing?.selection = "L"
        g.resize(from: old)
        XCTAssertEqual(g.steps[0].chartPasses, 4)
    }

    func testChartNotesJoinTheInstructions() {
        let steps = guide("CHART A\nKey\nKnit RS, purl WS.\nRepeat Chart A 9 times\nCHART B: work 2 times\nYOKE\nFollow Chart A.\nThen work Chart B.").steps
        XCTAssertEqual(steps.map(\.chartID), [a.id, b.id])
        XCTAssertEqual(steps.map(\.chartPasses), [9, 2])
    }

    func testGaugeAndNeedleLengthsAreNotWork() {
        let draft = guide("GAUGE\n20 sts x 28 rows = 10 cm in stockinette stitch.\nMATERIALS\n3 mm 60 cm circular needle.\nYOKE\nFollow Chart A twice.", charts: [a])
        XCTAssertEqual(draft.steps.map(\.title), ["Yoke"])
        XCTAssertTrue(draft.skipped.isEmpty)
        XCTAssertNil(WorkWording.length("With 60 cm circular needles, knit 5 rounds."))
        let missed = guide("GAUGE\nWork 2x2 rib for 10 cm.\nYOKE\nFollow Chart A.", charts: [a])
        XCTAssertEqual(missed.skipped.map(\.text), ["Work 2x2 rib for 10 cm."])
    }

    /// Long prose, wrapped lines, a length in brackets and a second "repeat" for an optional edging.
    func testAWholeGarmentReadsInOrder() {
        let front = """
            Willow Cape
            By Example Studio
            Sizes: S (M) L
            Length: 50 cm (from the stockinette yoke, incl. garter)
            Gauge: 4 mm needle: 20 sts = 10 cm
            PATTERN
            Willow Cape starts at the neck. A tall ribbed neck comes first and is turned in. The
            work is then carried on in stockinette stitch, with a lace panel on both sides. The cape in the picture
            with extra mohair has a neck of its own that was made shorter and is worked to 12 cm.

            ABOUT INCREASES AND DECREASES
            Bind off: Knit 2 stitches, *pass the first over the second, knit 1*, repeat *-* to the end.
            CAPE
            SHAWL
            The cape is worked in the round with two strands. The ribbed neck is worked on 3 mm circular needle (40 cm). The body is
            then worked on 4 mm circular needle (40 cm and later 80 cm).
            Work as follows:
            Cast on 80 (88) 96 sts on 3 mm circular needle (40 cm). Work in the
            round in 2 x 2 rib (k2, p2) until the neck measures approx. 18 cm. If you like a shorter
            neck, work until it measures approx. 12 cm.
            Change to 4 mm circular needle (40 cm). On the next round, increase 10 (12) 14 sts evenly. The lace panel (Chart A) is now worked at the front and back.
            Round 1: K 10, work Chart A, k 20, work Chart A, k 10.
            Round 2: K 10, M1R, work Chart A, M1L, k 20, M1R, work Chart A, M1L, k 10.
            Repeat Round 1 and 2 until you have worked a total of 28 increase rounds. This corresponds to 7 repeats of Chart A. The work will measure approx. 30 cm. Work 1
            round in stockinette stitch, and at the same time decrease 1 st on each side of each chart (= 4 sts decreased) = 188 sts.
            Work garter stitch in the round for a firm edge, as follows:
            Round 1: Knit
            Round 2: Purl
            Repeat these 2 rounds a total of 4 times (= 8 rounds). If you add fringe, repeat Round 1 and 2 a total of 2 times. Bind off loosely.
            FRINGE
            Cut strands approx. 25 cm long. Pull each one through the edge from the wrong side to the right side.
            See video on YouTube
            Willow Chart: https://www.youtube.com/watch?v=example
            """
        let draft = guide(front, charts: [a])
        let steps = draft.steps
        XCTAssertEqual(steps.map(\.title), ["Cast on", "Shawl · 2×2 ribbing", "Shawl", "Chart A", "Stockinette stitch", "Garter stitch", "Bind off", "Fringe"])
        XCTAssertEqual(steps.map { $0.stopText(in: [a], sizing: nil) },
            [nil, "Until 18 cm", nil, "7 repeats · 56 rows", "1 row", "4 repeats · 8 rows", nil, nil])
        XCTAssertTrue(draft.skipped.isEmpty, "\(draft.skipped)")
    }

    func testChartOnItsOwnStopsWithTheGuide() {
        var p = KnittingProject(name: "Lace")
        p.charts = [a]
        XCTAssertNil(p.plannedRepeats(for: a))
        let step = GuideStep(title: "Yoke", instruction: "", pageNumber: 1, chartID: a.id, chartPasses: 2)
        p.pattern = PatternGuide(filename: "k.pdf", displayName: "K", pages: [], steps: [step], warnings: [])
        XCTAssertEqual(p.plannedRepeats(for: a), 2)
        var chart = a
        for _ in 0..<40 { chart.advanceRow(repeatGoal: p.plannedRepeats(for: chart)) }
        XCTAssertTrue(chart.finished)
        XCTAssertEqual(chart.repeatNumber, 2)
        chart.repeatGoal = 0
        XCTAssertNil(p.plannedRepeats(for: chart))
        chart.repeatGoal = 5
        XCTAssertEqual(p.plannedRepeats(for: chart), 5)
    }

    func testRebuildKeepsYourPlace() throws {
        var old = PatternGuide(filename: "k.pdf", displayName: "K", pages: [], steps: [
            GuideStep(title: "Cast on", instruction: "Cast on 96 sts.", pageNumber: 1, isComplete: true, castOn: CastOn(count: 96, target: 96)),
            GuideStep(title: "Chart A", instruction: "Work Chart A 2x.\nWork 2x2 ribbing for 20 cm.", pageNumber: 1, chartID: a.id, chartPasses: 2, rowsWorked: 11),
        ], warnings: [])
        old.activeStepID = old.steps[1].id
        var new = old
        new.steps = guide("BODY\nCast on 96 sts.\nWork Chart A 2x.\nWork 2x2 ribbing for 20 cm.", charts: [a]).steps
        new.carryProgress(from: old)
        XCTAssertEqual(new.steps.map(\.isComplete), [true, false, false])
        XCTAssertEqual(new.steps[0].castOn?.count, 96)
        XCTAssertEqual(new.steps[1].rowsWorked, 11)
        XCTAssertNil(new.steps[2].rowsWorked)
        XCTAssertEqual(new.active?.chartID, a.id)
        XCTAssertEqual(Set(new.steps.map(\.id)).count, 3)
    }
}

final class LibraryTests: XCTestCase {
    func testSavedPatternStartsAFreshProject() throws {
        var chart = KnittingChart(name: "Chart A", rows: 4, columns: 4)
        chart.currentRow = 3
        chart.imageFilename = "page.jpg"
        let step = GuideStep(title: "Yoke", instruction: "Work Chart A 2 (3, 4) times.", pageNumber: 1, isComplete: true,
            chartID: chart.id, chartPasses: 3, rowsWorked: 7)
        var guide = PatternGuide(filename: "a.pdf", displayName: "Old name", pages: [], steps: [step], warnings: [])
        guide.sizing = PatternSizing(order: "S, M, L", selection: "M")
        var saved = SavedPattern(title: "Rose Yoke", filename: "a.pdf")
        XCTAssertFalse(saved.isReady)
        saved.keep(guide, charts: [chart])
        XCTAssertNil(saved.guide?.sizing?.selection)
        XCTAssertEqual(saved.guide?.steps.first?.openEnded, true)
        let one = try XCTUnwrap(saved.copyForProject(sizing: PatternSizing(order: "S, M, L", selection: "L")))
        let two = try XCTUnwrap(saved.copyForProject())
        XCTAssertEqual(one.guide.displayName, "Rose Yoke")
        XCTAssertEqual(one.guide.steps[0].chartPasses, 4)
        XCTAssertNil(one.guide.steps[0].rowsWorked)
        XCTAssertFalse(one.guide.steps[0].isComplete)
        XCTAssertEqual(one.guide.steps[0].chartID, one.charts[0].id)
        XCTAssertEqual(one.charts[0].currentRow, 1)
        XCTAssertNotEqual(one.charts[0].id, two.charts[0].id)
        let data = AppData(patterns: [saved])
        XCTAssertTrue(data.allMediaFiles.contains("page.jpg"))
        try data.validate()
        XCTAssertEqual(try JSONDecoder().decode(AppData.self, from: JSONEncoder().encode(data)), data)
    }

    func testDesigners() {
        func page(_ text: String) -> [PatternPage] { [PatternPage(number: 1, text: text, usedOCR: false)] }
        XCTAssertEqual(PatternPlan.designer(page("Rose Yoke\nby Anna Example\nMaterials"), known: []), "Anna Example")
        XCTAssertEqual(PatternPlan.designer(page("ROSE\nDESIGNED BY ANNA EXAMPLE"), known: []), "Anna Example")
        XCTAssertEqual(PatternPlan.designer(page("Rose Yoke\n© petite-example 2026"), known: ["Petite Example"]), "Petite Example")
        XCTAssertEqual(PatternPlan.designer(page("Rose Yoke\nby hand or machine"), known: []), "")
        XCTAssertEqual(SavedPattern.designers([
            SavedPattern(title: "1", designer: "Anna", createdAt: Date(timeIntervalSince1970: 1), filename: "1.pdf"),
            SavedPattern(title: "2", designer: " anna ", createdAt: Date(timeIntervalSince1970: 0), filename: "2.pdf"),
            SavedPattern(title: "3", filename: "3.pdf"),
        ]), ["Anna"])
    }

    func testRemovedYarnCanBeChosenAgain() throws {
        var yarn = YarnEntry(name: "Merino", brand: "Example Mill", colourway: "Moss", weight: "DK", skeins: 4,
            gramsPerSkein: 50, metresPerSkein: 120, location: "Box 2", photoFilename: "y.jpg")
        var data = AppData(yarns: [yarn])
        data.removeYarn(yarn.id)
        XCTAssertEqual(data.yarns, [])
        let kept = try XCTUnwrap(data.knownYarns.first { $0.name == "Merino" })
        XCTAssertEqual(kept.metresPerSkein, 120)
        XCTAssertNil(kept.photoFilename)
        XCTAssertFalse(data.allMediaFiles.contains("y.jpg"))
        var typed = YarnEntry(name: "mer")
        XCTAssertEqual(YarnEntry.suggestions(for: typed, in: data.knownYarns).map(\.name), ["Merino"])
        typed.applySpecs(kept)
        XCTAssertTrue(YarnEntry.suggestions(for: typed, in: data.knownYarns).isEmpty)
        XCTAssertEqual(data.yarnOptions(\.colourway, for: typed), ["Moss"])
        XCTAssertEqual(data.yarnOptions(\.weight).prefix(2), ["DK", "Lace"])
        yarn.id = UUID()
        data.yarns = [yarn]
        data.removeYarn(yarn.id)
        XCTAssertEqual(data.yarnHistory?.count, 1)
        try data.validate()
    }

    func testEveryColourStaysReadable() {
        let seeds = Appearance.Theme.allCases.map(\.seed) + ["FFFF00", "00FF00", "0000FF", "FF0000", "000000", "FFFFFF", "00FFFF", "808080"]
        for palette in seeds.map(Palette.init(seed:)) + [.rose] {
            func ratio(_ a: String, _ b: String) -> Double { RGB(hex: a)!.contrast(RGB(hex: b)!) }
            for (front, back, least) in [
                (palette.onSoft, palette.soft, 4.5), (palette.onSoft, palette.pale, 4.5), (palette.onSoft, palette.faint, 4.5),
                (palette.onSoft, palette.medium, 4.2), (Palette.onDeep, palette.deep, 4.5), (palette.ink, palette.page, 7),
                (palette.ink, palette.card, 7), (palette.inkDark, palette.pageDark, 7), (palette.inkDark, palette.cardDark, 7),
                (palette.strong, palette.card, 3.5), (palette.strongDark, palette.pageDark, 4),
            ] {
                XCTAssertGreaterThanOrEqual(ratio(front, back), least, "\(front) on \(back) in \(palette)")
            }
        }
    }

    func testAppearanceIsOptionalInOldSaves() throws {
        let old = Data(#"{"name":"A","sundayReminder":false,"simpleLockScreenTimer":true}"#.utf8)
        var prefs = try JSONDecoder().decode(UserPreferences.self, from: old)
        XCTAssertNil(prefs.appearance)
        prefs.appearance = Appearance(theme: .custom, customColour: "336699", text: .serif, headings: .matching, size: 1.15, mode: .dark)
        XCTAssertEqual(try JSONDecoder().decode(UserPreferences.self, from: JSONEncoder().encode(prefs)), prefs)
        XCTAssertNoThrow(try AppData(preferences: prefs).validate())
        prefs.appearance?.size = 9
        XCTAssertThrowsError(try AppData(preferences: prefs).validate())
    }
}

#if canImport(UIKit) && !SWIFT_PACKAGE
    import UIKit

    final class ScannedPatternTests: XCTestCase {
        /// Two pages drawn the way a pattern is laid out, read back through PDFKit and Vision.
        func testRibbingAndRepeatsSurviveARealScan() throws {
            let text = """
                Garden Pullover
                Designed by Anna Example
                BODY
                Cast on 96 sts with 3 mm needles.
                The body is worked in 2x2 rib until it measures 20 cm.
                Change to 4 mm needles and knit 1 round.
                Work Chart A 9 times.
                Work 2x2 ribbing for 20 cm.
                Work Chart B 2x, then work 2x2 rib for 5 cm.
                Bind off loosely.
                """
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
            defer { try? FileManager.default.removeItem(at: url) }
            let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595, height: 842))
            try renderer.writePDF(to: url) { context in
                context.beginPage()
                (text as NSString).draw(
                    in: CGRect(x: 50, y: 60, width: 500, height: 700), withAttributes: [.font: UIFont.systemFont(ofSize: 14)])
                context.beginPage()
                for (name, top, rows) in [("Chart A", 90.0, 8), ("Chart B", 430.0, 6)] {
                    (name as NSString).draw(at: CGPoint(x: 80, y: top - 26), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 15)])
                    let lines = UIBezierPath()
                    for row in 0...rows {
                        lines.move(to: CGPoint(x: 80, y: top + Double(row) * 30))
                        lines.addLine(to: CGPoint(x: 80 + 12 * 30, y: top + Double(row) * 30))
                    }
                    for column in 0...12 {
                        lines.move(to: CGPoint(x: 80 + Double(column) * 30, y: top))
                        lines.addLine(to: CGPoint(x: 80 + Double(column) * 30, y: top + Double(rows) * 30))
                    }
                    lines.lineWidth = 1
                    lines.stroke()
                }
            }
            for ocr in [false, true] {
                let scan = try PDFScanner.scan(url: url, title: "File", forceOCR: ocr) { _, _ in }
                let charts = scan.proposals.map { $0.chart(filename: nil) }
                XCTAssertEqual(charts.map(\.rows), [8, 6], "OCR \(ocr)")
                let steps = PatternPlan.make(pages: scan.pages, charts: charts).steps
                XCTAssertEqual(steps.filter { $0.chartID != nil }.map(\.chartPasses), [9, 2], "OCR \(ocr)")
                XCTAssertEqual(
                    steps.compactMap { $0.chartID == nil ? WorkWording.lengthGoal($0.instruction) : nil }, ["20 cm", "20 cm", "5 cm"],
                    "OCR \(ocr)")
                XCTAssertEqual(PatternPlan.designer(scan.pages, known: []), "Anna Example", "OCR \(ocr)")
            }
        }
    }
#endif
