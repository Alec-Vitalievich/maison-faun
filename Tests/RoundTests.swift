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
    /// If the expected sections change here, raise GuideBuilder.version so saved patterns are offered the new ones.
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
            Repeat these 2 rounds a total of 4 times (= 8 rounds, which makes 4 garter ridges). If you add fringe, repeat Round 1 and 2 a total of 2 times (= 4 rounds, or 2 garter ridges). Bind off loosely.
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

    /// Fabric or paving in a photo has dark lines at regular gaps, but uneven ink and mottled squares.
    func testPhotoTextureIsNotAChart() throws {
        let w = 400, h = 300
        var seed: UInt64 = 7
        func random(_ n: Int) -> Int {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int(seed >> 33) % n
        }
        func page(photo: Bool) -> ChartRaster {
            var rgba = [UInt8](repeating: 255, count: w * h * 4)
            for y in 60...90 {
                for x in 80...200 {
                    let rule = (x - 80) % 12 == 0 || (y - 60) % 15 == 0
                    let shade = photo ? (rule ? 20 + random(80) : 150 + random(100)) : rule ? 90 : 255
                    for k in 0..<3 { rgba[4 * (y * w + x) + k] = UInt8(shade) }
                }
            }
            return ChartRaster(width: w, height: h, rgba: rgba)
        }
        XCTAssertEqual(GridFinder.find(page(photo: true)), [])
        let drawn = GridFinder.find(page(photo: false))
        XCTAssertEqual(drawn.map(\.rows), [2])
        XCTAssertEqual(drawn.map(\.columns), [10])
    }

    /// Pasted pictures of charts are often resized, so one row can be a few pixels shorter than the next.
    func testUnevenRowsAreAllCounted() throws {
        let w = 420, h = 340
        let rules = [30, 61, 95, 126, 161, 192, 224, 254, 285]
        for flipped in [false, true] {
            var rgba = [UInt8](repeating: 255, count: w * h * 4)
            for y in 30...285 {
                for x in 40...337 where (x - 40) % 33 == 0 || rules.contains(y) {
                    let row = flipped ? 315 - y : y
                    for k in 0..<3 { rgba[4 * (row * w + x) + k] = 100 }
                }
            }
            let grid = try XCTUnwrap(GridFinder.find(ChartRaster(width: w, height: h, rgba: rgba)).first)
            XCTAssertEqual(grid.rows, 8)
            XCTAssertEqual(grid.columns, 9)
            XCTAssertEqual(grid.crop.top, 30 / Double(h), accuracy: 0.004)
            XCTAssertEqual(grid.crop.height, 255 / Double(h), accuracy: 0.004)
        }
    }

    /// Sleeves under their own heading, a sentence that runs over the page, and short rows apart from the knitting after them.
    func testShortRowsHaveTheirOwnSection() throws {
        let pages = [
            """
            UPPER BACK
            Cast on 60 (64) 70 sts.
            Purl one row.
            Knit to 4 sts beyond the second marker, German short row turn, purl to 4 sts beyond the first marker, German short row turn.
            Repeat the German short rows, working 4 sts past the last turn each time, until all sts are worked.
            Knit back and forth with no shaping until the back measures 12 (13) 14 cm.
            ALL INCREASES ARE ON THE SAME SIDE (LEFT)
            Knit to 1 st before the end, m1r, k1.
            NECK EDGE
            Cast on 3 sts on the left needle.
            Sew the ends together.
            Puff Sleeve Instructions:
            Pick up and knit every other stitch around the armhole. Place a marker at the top.
            Now knit to 8 (9) 10 sts past the top marker, German short row turn, and purl to 8 (9) 10 sts

            """,
            """
            past the top marker, German short row turn. Work in this manner until you reach the markers. Now knit in the round with no shaping for 5 cm.
            Bind off loosely.
            BLOCKING AND FINISHING
            Gently block the top and weave in all ends.
            """,
        ].enumerated().map { PatternPage(number: $0.offset + 1, text: $0.element, usedOCR: false) }
        let steps = PatternPlan.make(pages: pages, charts: []).steps
        XCTAssertEqual(steps.map(\.title), [
            "Cast on", "Upper Back · Short rows", "Upper Back", "Cast on", "Puff Sleeve · Short rows", "Puff Sleeve",
            "Blocking And Finishing",
        ])
        let sleeve = try XCTUnwrap(steps.first { $0.title == "Puff Sleeve · Short rows" })
        XCTAssertTrue(sleeve.instruction.contains("purl to 8 (9) 10 sts past the top marker"), sleeve.instruction)
        XCTAssertTrue(sleeve.instruction.hasSuffix("until you reach the markers."), sleeve.instruction)
        XCTAssertNil(sleeve.stopText(in: [], sizing: nil))
        XCTAssertEqual(steps[2].stopText(in: [], sizing: nil), "Until 12 (13) 14 cm")
        XCTAssertEqual(steps[5].stopText(in: [], sizing: nil), "Until 5 cm")

        // A pattern saved by the version before is offered the new sections and keeps its place.
        var old = PatternGuide(filename: "k.pdf", displayName: "K", pages: pages, steps: [
            GuideStep(title: "Cast on", instruction: "Cast on 60 (64) 70 sts.", pageNumber: 1, isComplete: true, castOn: CastOn(count: 60)),
            GuideStep(title: "Upper Back", instruction: steps[1].instruction + "\n" + steps[2].instruction, pageNumber: 1, rowsWorked: 6),
        ], warnings: [], builderVersion: 5)
        old.activeStepID = old.steps[1].id
        let better = try XCTUnwrap(old.improved(charts: []))
        XCTAssertEqual(better.active?.title, "Upper Back · Short rows")
        XCTAssertEqual(better.active?.rowsWorked, 6)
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

    func testRebuildKeepsAChartWhoseWordingIsSplitDifferently() throws {
        let text = "BODY\nCast on 96 sts.\nWork 2x2 ribbing for 5 cm.\nChange to 4 mm needles and knit 1 round.\nWork Chart A 9 times.\nWork 2x2 ribbing for 20 cm."
        func rebuilt(_ rows: Int, done: Bool) -> PatternGuide {
            var old = PatternGuide(filename: "k.pdf", displayName: "K", pages: [], steps: [
                GuideStep(title: "Cast on", instruction: "Cast on 96 sts.\nWork 2x2 ribbing for 5 cm.\nChange to 4 mm needles and knit 1 round.", pageNumber: 1, isComplete: true, castOn: CastOn(count: 96, target: 96)),
                GuideStep(title: "Chart A", instruction: "Work Chart A 9 times.\nWork 2x2 ribbing for 20 cm.", pageNumber: 1, isComplete: done, chartID: a.id, chartPasses: 1, rowsWorked: rows),
            ], warnings: [])
            old.activeStepID = old.steps[1].id
            var new = old
            new.steps = guide(text, charts: [a]).steps
            // As the desk words it when the plain round is kept with the chart.
            let i = new.steps.firstIndex { $0.chartID == a.id }!
            new.steps[i].instruction = "Change to 4 mm needles and knit 1 round.\nWork Chart A 9 times."
            new.carryProgress(from: old)
            return new
        }
        let going = rebuilt(20, done: false)
        XCTAssertEqual(going.active?.chartID, a.id)
        XCTAssertEqual(going.active?.rowsWorked, 20)
        XCTAssertEqual(going.active?.repeatProgress(in: [a])?.title, "Repeat 3 of 9")
        XCTAssertEqual(Set(going.steps.map(\.id)).count, going.steps.count)
        XCTAssertEqual(rebuilt(72, done: true).steps.first { $0.chartID == a.id }?.isComplete, true)
        // Two new uses of a chart that was worked in one section can't be told apart.
        var old = going
        old.steps = [GuideStep(title: "Chart A", instruction: "Old words.", pageNumber: 1, chartID: a.id, rowsWorked: 5)]
        var new = old
        new.steps = guide("BODY\nWork Chart A twice.\nWork 2x2 ribbing for 5 cm.\nWork Chart A once.", charts: [a]).steps
        new.carryProgress(from: old)
        XCTAssertTrue(new.steps.allSatisfy { $0.rowsWorked == nil })
    }

    /// 2.6 hid the ribbing in the cast-on and turned the introduction into a chart section.
    private func dated(active: Int, rows: Int? = nil, done: Int = 0) -> PatternGuide {
        let text = "Willow Cape\nCAPE DETAILS\nCast on 80 sts.\nWork in 2x2 rib until the neck measures 18 cm.\nChange to 4 mm needles.\nWork Chart A 7 times.\nWork 2x2 ribbing for 5 cm.\nBind off."
        var old = PatternGuide(filename: "k.pdf", displayName: "K", pages: [PatternPage(number: 1, text: text, usedOCR: false)], steps: [
            GuideStep(title: "Cast on", instruction: "Cast on 80 sts.", pageNumber: 1, castOn: CastOn(count: 0, target: 80)),
            GuideStep(title: "Chart A", instruction: "Work Chart A 7 times.\nWork 2x2 ribbing for 5 cm.", pageNumber: 1, chartID: a.id, chartPasses: 1),
            GuideStep(title: "Bind off", instruction: "Bind off.", pageNumber: 1),
        ], warnings: [], builderVersion: 3)
        for i in 0..<done { old.steps[i].isComplete = true }
        old.steps[active].rowsWorked = rows
        old.activeStepID = old.steps[active].id
        return old
    }

    func testSavedInstructionsAreOfferedAgainAfterAnUpdate() throws {
        var chart = a
        chart.sourcePage = 1
        var own = b
        own.name = "My motif"
        // Not started yet: the missed ribbing comes before the chart.
        let waiting = try XCTUnwrap(dated(active: 1, done: 1).improved(charts: [chart, own]))
        XCTAssertEqual(waiting.steps.map(\.chartID), [nil, nil, chart.id, nil, nil])
        XCTAssertEqual(waiting.steps.map(\.isComplete), [true, false, false, false, false])
        XCTAssertEqual(waiting.active?.stopText(in: [chart], sizing: nil), "Until 18 cm")
        XCTAssertEqual(waiting.steps[2].chartPasses, 7)
        XCTAssertEqual(waiting.previousSteps?.count, 3)
        XCTAssertFalse(waiting.isDated)
        XCTAssertNil(waiting.improved(charts: [chart, own]))
        // Already on the chart: what came before it is behind you.
        let going = try XCTUnwrap(dated(active: 1, rows: 20, done: 1).improved(charts: [chart, own]))
        XCTAssertEqual(going.active?.chartID, chart.id)
        XCTAssertEqual(going.active?.rowsWorked, 20)
        XCTAssertEqual(going.steps.map(\.isComplete), [true, true, false, false, false])
        // The finished chart section hid the last ribbing, so that comes before binding off.
        let later = try XCTUnwrap(dated(active: 2, done: 2).improved(charts: [chart, own]))
        XCTAssertEqual(later.active?.stopText(in: [chart], sizing: nil), "Until 5 cm")
        XCTAssertEqual(later.steps.map(\.isComplete), [true, false, true, false, false])
        // The same goes for ribbing buried in a finished cast-on.
        var buried = dated(active: 1, done: 1)
        buried.steps[0].instruction = "Cast on 80 sts.\nWork in 2x2 rib until the neck measures 18 cm.\nChange to 4 mm needles."
        let found = try XCTUnwrap(buried.improved(charts: [chart, own]))
        XCTAssertEqual(found.steps.map(\.isComplete), [true, false, false, false, false])
        XCTAssertEqual(found.active?.stopText(in: [chart], sizing: nil), "Until 18 cm")
        // An ordinary section showed all its wording, so its parts are done with it.
        var split = dated(active: 1, done: 1)
        split.steps.insert(GuideStep(title: "Neck", instruction: "Hold two strands together.\nWork in 2x2 rib until the neck measures 18 cm.", pageNumber: 1, isComplete: true), at: 1)
        XCTAssertEqual(split.improved(charts: [chart, own])?.active?.chartID, chart.id)
        // Finished knitting stays finished, and is never asked about.
        XCTAssertNil(dated(active: 2, done: 3).improved(charts: [chart, own]))
        XCTAssertTrue(dated(active: 2, done: 3).rebuilt(charts: [chart, own]).steps.allSatisfy(\.isComplete))
        // Nothing to offer when this version reads the pattern the same way.
        var same = waiting
        same.builderVersion = 3
        XCTAssertNil(same.improved(charts: [chart, own]))
    }
}

/// Charts saved before 2.6.1 were framed on a smaller picture than the one kept with the project.
final class ChartPlacementTests: XCTestCase {
    private let page = ChartPlacement.Size(width: 595, height: 842)
    private func paper(_ w: Int, _ h: Int) -> ChartRaster {
        ChartRaster(width: w, height: h, rgba: [UInt8](repeating: 255, count: w * h * 4))
    }
    /// A page with a heading, a footer and one grid, drawn at a scale and offset.
    private func draw(_ w: Int, _ h: Int, scale: Double, x: Double = 0, y: Double = 0, rows: Int = 12) -> ChartRaster {
        var image = paper(w, h)
        func fill(_ left: Double, _ top: Double, _ width: Double, _ height: Double) {
            for row in Int(y + top * scale)..<Int(y + top * scale) + max(1, Int(height * scale)) {
                for column in Int(x + left * scale)..<Int(x + left * scale) + max(1, Int(width * scale)) {
                    for part in 0..<3 { image.rgba[(row * w + column) * 4 + part] = 0 }
                }
            }
        }
        fill(40, 40, 80, 8)
        fill(200, 790, 200, 8)
        for line in 0...rows { fill(37, 90 + Double(line) * 17, 21 * 16 + 1, 1) }
        for line in 0...21 { fill(37 + Double(line) * 16, 90, 1, Double(rows) * 17 + 1) }
        return image
    }
    private func chart(_ crop: ChartCrop) -> KnittingChart {
        var chart = KnittingChart(name: "Chart A", rows: 12, columns: 21)
        chart.crop = crop
        chart.sourcePage = 1
        return chart
    }
    private func assertSame(_ a: ChartCrop?, _ b: ChartCrop, line: UInt = #line) {
        guard let a else { return XCTFail("No frame", line: line) }
        for (x, y) in [(a.left, b.left), (a.top, b.top), (a.width, b.width), (a.height, b.height)] {
            XCTAssertEqual(x, y, accuracy: 0.006, line: line)
        }
    }

    func testAnOldFrameMovesOntoTheChart() throws {
        let scan = draw(1413, 2000, scale: 1, x: 409, y: 579)
        let saved = draw(1979, 2800, scale: 1, x: 692, y: 979)
        let fresh = draw(1979, 2800, scale: 2800.0 / 842)
        let old = try XCTUnwrap(GridFinder.find(scan).first)
        let right = try XCTUnwrap(GridFinder.find(fresh).first)
        XCTAssertEqual([right.rows, right.columns], [12, 21])
        XCTAssertTrue(ChartPlacement.isShrunk(saved, page: page))
        XCTAssertFalse(ChartPlacement.isShrunk(fresh, page: page))
        XCTAssertFalse(ChartPlacement.isShrunk(fresh))
        XCTAssertTrue(ChartPlacement.samePage(saved, fresh, page: page))
        XCTAssertFalse(ChartPlacement.samePage(saved, draw(1979, 2800, scale: 2800.0 / 842, rows: 30), page: page))
        let size = ChartPlacement.Size(width: 1979, height: 2800)
        assertSame(ChartPlacement.repaired(chart(old.crop), saved: size, page: page, grids: [right]), right.crop)
        // No grid lines to check against, or framed by hand on the saved picture.
        assertSame(ChartPlacement.repaired(chart(old.crop), saved: size, page: page, grids: []), right.crop)
        var byHand = chart(try XCTUnwrap(GridFinder.find(saved).first).crop)
        byHand.alignedOnDesk = true
        assertSame(ChartPlacement.repaired(byHand, saved: size, page: page, grids: [right]), right.crop)
        // Without its PDF, the old picture still opens on the chart.
        assertSame(ChartPlacement.locate(chart(old.crop), in: saved), byHand.crop)
    }

    func testAGoodFrameIsLeftAlone() throws {
        let fresh = draw(1979, 2800, scale: 2800.0 / 842)
        let crop = try XCTUnwrap(GridFinder.find(fresh).first).crop
        XCTAssertEqual(ChartPlacement.locate(chart(crop), in: fresh), crop)
        // Pale marks that are not a clear grid keep the frame you confirmed.
        var pale = paper(300, 300)
        for x in 100..<200 { for part in 0..<3 { pale.rgba[(150 * 300 + x) * 4 + part] = 200 } }
        let frame = ChartCrop(left: 0.2, top: 0.2, width: 0.6, height: 0.6)
        XCTAssertEqual(ChartPlacement.locate(chart(frame), in: pale), frame)
        XCTAssertNil(ChartPlacement.locate(chart(frame), in: paper(300, 300)))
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
        /// A chart saved by 2.6.0 is drawn again from its PDF and framed correctly.
        func testAnOldChartIsRepairedFromItsPDF() throws {
            let folder = FileManager.default.temporaryDirectory
            let url = folder.appendingPathComponent(UUID().uuidString + ".pdf")
            let picture = folder.appendingPathComponent(UUID().uuidString + ".jpg")
            defer { for file in [url, picture] { try? FileManager.default.removeItem(at: file) } }
            let page = CGRect(x: 0, y: 0, width: 595, height: 842)
            func draw() {
                ("CHART A" as NSString).draw(at: CGPoint(x: 37, y: 40), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 15)])
                ("Knit on the right side" as NSString).draw(at: CGPoint(x: 120, y: 790), withAttributes: [.font: UIFont.systemFont(ofSize: 12)])
                let lines = UIBezierPath()
                for row in 0...12 {
                    lines.move(to: CGPoint(x: 37, y: 90 + row * 17))
                    lines.addLine(to: CGPoint(x: 37 + 21 * 16, y: 90 + row * 17))
                }
                for column in 0...21 {
                    lines.move(to: CGPoint(x: 37 + column * 16, y: 90))
                    lines.addLine(to: CGPoint(x: 37 + column * 16, y: 90 + 12 * 17))
                }
                lines.lineWidth = 1
                lines.stroke()
            }
            try UIGraphicsPDFRenderer(bounds: page).writePDF(to: url) { $0.beginPage(); draw() }
            func shrunk(_ w: CGFloat, _ h: CGFloat) -> UIImage {
                let format = UIGraphicsImageRendererFormat()
                format.scale = 1
                format.opaque = true
                return UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: format).image { context in
                    UIColor.white.setFill()
                    context.fill(CGRect(x: 0, y: 0, width: w, height: h))
                    context.cgContext.translateBy(x: (w - 595) / 2, y: (h - 842) / 2)
                    draw()
                }
            }
            try XCTUnwrap(shrunk(1979, 2800).jpegData(compressionQuality: 0.88)).write(to: picture)
            let scan = try PDFScanner.raster(XCTUnwrap(shrunk(1413, 2000).cgImage))
            var chart = KnittingChart(name: "Chart A", rows: 12, columns: 21)
            chart.crop = try XCTUnwrap(GridFinder.find(scan).first).crop
            chart.sourcePage = 1
            let result = try XCTUnwrap(PDFScanner.redraw(url, page: 1, picture: picture, charts: [chart]))
            let crop = try XCTUnwrap(result.crops[chart.id])
            XCTAssertEqual(crop.left, 37.0 / 595, accuracy: 0.004)
            XCTAssertEqual(crop.top, 90.0 / 842, accuracy: 0.004)
            XCTAssertEqual(crop.width, 336.0 / 595, accuracy: 0.004)
            XCTAssertEqual(crop.height, 204.0 / 842, accuracy: 0.004)
            // Once drawn again, there is nothing left to repair.
            try result.jpeg.write(to: picture)
            XCTAssertNil(PDFScanner.redraw(url, page: 1, picture: picture, charts: [chart]))
        }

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

/// Problems found by testing 2.7.0 more deeply.
final class DeepTestFixes: XCTestCase {
    private func project(_ steps: [GuideStep], counters: [RowCounter]) -> KnittingProject {
        var p = KnittingProject(name: "Cardigan")
        p.counters = counters
        p.pattern = PatternGuide(
            filename: "k.pdf", displayName: "Cardigan", pages: [], steps: steps, warnings: [], activeStepID: steps.first?.id)
        return p
    }

    func testRelinkingTheSameCounterKeepsYourPlace() {
        let body = GuideStep(title: "Body", instruction: "Knit 40 rows.", pageNumber: 1, rowsWorked: 6, rowGoal: 40)
        // "Rows" is a running total over every section.
        var p = project(
            [body],
            counters: [
                RowCounter(name: "Rows", value: 31, countsTowardStatistics: true), RowCounter(name: "Repeats", value: 3),
            ])
        p.alignGuide(select: true)
        XCTAssertEqual(p.guideRow, 7)
        p.linkGuide(to: p.counters[0].id)
        XCTAssertEqual(p.guideRow, 7)
        XCTAssertEqual(p.counters[0].value, 31)
        p.linkGuide(to: p.counters[1].id)
        XCTAssertEqual(p.guideCounter?.id, p.counters[1].id)
        XCTAssertEqual(p.guideRow, 3)
        p.linkGuide(to: p.counters[0].id)
        XCTAssertEqual(p.guideCounter?.id, p.counters[0].id)
        XCTAssertEqual(p.guideRow, 3)
        XCTAssertEqual(p.counters[0].value, 31)
        p.linkRowsToGuide = false
        p.linkGuide(to: p.counters[0].id)
        XCTAssertEqual(p.linkRowsToGuide, true)
        XCTAssertEqual(p.guideRow, 3)
    }

    func testTwoSectionsWithOneNameKeepTheirOwnRows() throws {
        let first = GuideStep(title: "Sleeve", instruction: "Knit 40 rows.", pageNumber: 1, rowGoal: 40)
        let second = GuideStep(title: "Sleeve", instruction: "Knit 40 rows.", pageNumber: 2, rowGoal: 40)
        var p = project([first, second], counters: [RowCounter(name: "Sleeve", value: 1)])
        p.alignGuide(select: true)
        var data = AppData(projects: [p])
        for _ in 0..<5 { try data.workRow(projectID: p.id, stepID: first.id, delta: 1) }
        XCTAssertEqual(data.projects[0].guideRow, 6)
        data.projects[0].pattern?.activeStepID = second.id
        data.projects[0].alignGuide(select: true, newSection: true)
        data.projects[0].alignGuide(select: false)
        XCTAssertEqual(data.projects[0].guideRow, 1)
        XCTAssertEqual(data.projects[0].displayCount, 1)
        for _ in 0..<2 { try data.workRow(projectID: p.id, stepID: second.id, delta: 1) }
        XCTAssertEqual(data.projects[0].guideRow, 3)
        data.projects[0].pattern?.activeStepID = first.id
        data.projects[0].alignGuide(select: true, newSection: true)
        XCTAssertEqual(data.projects[0].guideRow, 6)
        XCTAssertEqual(data.projects[0].pattern?.steps.map(\.rowsWorked), [5, 2])
    }

    func testGoingBackToOldSectionsKeepsNewerRows() {
        let ids = (0..<3).map { _ in UUID() }
        func step(_ id: UUID, _ title: String, rows: Int = 0, done: Bool = false) -> GuideStep {
            var step = GuideStep(title: title, instruction: title, pageNumber: 1, rowsWorked: rows)
            step.id = id
            step.isComplete = done
            return step
        }
        var guide = PatternGuide(
            filename: "k.pdf", displayName: "Guide", pages: [],
            steps: [
                step(ids[0], "Hem", rows: 12, done: true), step(ids[1], "Body", rows: 9),
                step(UUID(), "Body, part 2"), step(ids[2], "Neck"),
            ], warnings: [], reviewed: true)
        guide.activeStepID = guide.steps[2].id
        guide.previousSteps = [step(ids[0], "Hem", rows: 4), step(ids[1], "Body"), step(ids[2], "Neck")]
        let restored = guide.restoringPrevious()
        XCTAssertEqual(restored?.steps.map(\.title), ["Hem", "Body", "Neck"])
        XCTAssertEqual(restored?.steps.map(\.rowsWorked), [12, 9, 0])
        XCTAssertEqual(restored?.steps.map(\.isComplete), [true, false, false])
        XCTAssertEqual(restored?.active?.id, ids[1])
        XCTAssertNil(restored?.previousSteps)
        guide.steps[1].isComplete = true
        XCTAssertEqual(guide.restoringPrevious()?.steps[1].isComplete, false)
        guide.steps[2].isComplete = true
        XCTAssertEqual(guide.restoringPrevious()?.steps[1].isComplete, true)
        XCTAssertNil(restored?.restoringPrevious())
    }

    func testCountsRowsThatAreNotNumbered() {
        let repeated = WorkWording.targets("Knit 1 row, purl 1 row, repeat these 2 rows 4 times.", chart: false)
        XCTAssertEqual(repeated.rowGoal, 8)
        XCTAssertEqual(repeated.rowRepeat, RowRepeat(first: 1, last: 2))
        XCTAssertEqual(
            WorkWording.targets("Knit 1 row, purl 1 row. Repeat the last 2 rows 3 more times.", chart: false).rowGoal, 8)
        XCTAssertEqual(WorkWording.targets("Knit 1 row, purl 1 row.", chart: false).rowGoal, 2)
        XCTAssertEqual(WorkWording.targets("Work 10 rows.", chart: false).rowGoal, 10)
        // A count that can’t be worked out is left open instead of stopping you early.
        XCTAssertNil(WorkWording.targets("Knit 1 row. Repeat these rows as needed.", chart: false).rowGoal)
    }

    func testPastedListingsReadThousandsAndDecimals() throws {
        func metres(_ text: String) -> Double? { YarnLookup.pasted(text, base: YarnEntry())?.metresPerSkein }
        XCTAssertEqual(metres("1,312 yards"), 1200)
        XCTAssertEqual(metres("1,000 m"), 1000)
        XCTAssertEqual(metres("262,5 m"), 262.5)
        XCTAssertEqual(metres("437 yards (400 meters)"), 400)
        XCTAssertEqual(YarnLookup.pasted("1,000 grams", base: YarnEntry())?.gramsPerSkein, 1000)
    }

    func testAClearedTitleStillHasAName() {
        XCTAssertEqual(SavedPattern(title: "  ", filename: "k.pdf").shownTitle, "Untitled pattern")
        XCTAssertEqual(SavedPattern(title: " Betty ", filename: "k.pdf").shownTitle, "Betty")
    }
}

#if canImport(UIKit)
    import UIKit

    /// The phone's own PDF drawing and text reading, on a made-up pattern.
    final class PhotoPatternTests: XCTestCase {
        private var seed: UInt64 = 11
        private func random(_ n: Int) -> Int {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int(seed >> 33) % n
        }
        private func picture(_ w: Int, _ h: Int, _ shade: (Int, Int) -> Int) throws -> UIImage {
            var bytes = [UInt8](repeating: 255, count: w * h * 4)
            for y in 0..<h { for x in 0..<w { let v = UInt8(shade(x, y)); for k in 0..<3 { bytes[4 * (y * w + x) + k] = v } } }
            let provider = try XCTUnwrap(CGDataProvider(data: Data(bytes) as CFData))
            return UIImage(cgImage: try XCTUnwrap(CGImage(
                width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)))
        }
        func testPhotosShortRowsAndUnevenChart() throws {
            let rules = [0, 31, 65, 96, 131, 162, 194, 224, 255]
            let chart = try picture(298, 256) { x, y in x % 33 == 0 || rules.contains(y) ? 100 : 255 }
            var photos: [UIImage] = []
            for n in 0..<8 {
                let across = 9 + n, down = 8 + 2 * n
                photos.append(try picture(across * 14 + 1, down * 4 + 1) { x, y in
                    x % across < 2 || y % down < 2 ? 15 + self.random(90) : 130 + self.random(125)
                })
            }
            let font = UIFont(name: "TimesNewRomanPSMT", size: 13)!
            func write(_ text: String, _ y: CGFloat) {
                (text as NSString).draw(in: CGRect(x: 72, y: y, width: 480, height: 640), withAttributes: [.font: font])
            }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("photo-pattern.pdf")
            try UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 612, height: 792)).writePDF(to: url) { context in
                context.beginPage()
                write("Example Top", 40)
                for (n, photo) in photos.enumerated() {
                    photo.draw(in: CGRect(x: 72 + 230 * (n % 2), y: 90 + 160 * (n / 2), width: Int(photo.size.width * 0.8), height: Int(photo.size.height * 0.8)))
                }
                context.beginPage()
                write("UPPER BACK\nCast on 60 (64) 70 sts.\nPurl one row.\nKnit to 4 sts beyond the second marker, German short row turn, purl back.\nKnit back and forth with no shaping until 12 (13) 14 cm.\nPuff Sleeve Instructions:\nPick up and knit every other stitch around the armhole.\nNow knit to 8 (9) 10 sts past the top marker, German short row turn, and purl to 8 (9) 10 sts", 72)
                context.beginPage()
                write("past the top marker, German short row turn. Work in this manner until you reach the markers. Now knit in the round with no shaping for 5 cm.\nRow 1: k2, yo, k2tog.\nRow 2: purl", 72)
                chart.draw(in: CGRect(x: 72, y: 200, width: 119, height: 102))
            }
            let scan = try PDFScanner.scan(url: url, title: "Top", forceOCR: false) { _, _ in }
            XCTAssertEqual(scan.proposals.map(\.page), [3])
            XCTAssertEqual(scan.proposals.map(\.grid.rows), [8])
            XCTAssertEqual(scan.proposals.map(\.grid.columns), [9])
            let steps = PatternPlan.make(pages: scan.pages, charts: scan.proposals.map { $0.chart(filename: nil) }).steps
            print("PHOTO TEST", steps.map(\.title), GridFinder.find(try PDFScanner.raster(photos[0].cgImage!)).count)
            XCTAssertEqual(Array(steps.map(\.title).prefix(5)), ["Cast on", "Upper Back · Short rows", "Upper Back", "Puff Sleeve · Short rows", "Puff Sleeve"])
            let sleeve = try XCTUnwrap(steps.first { $0.title == "Puff Sleeve · Short rows" }).instruction
            XCTAssertTrue(sleeve.contains("10 sts past the top marker"), sleeve)
        }
    }
#endif
