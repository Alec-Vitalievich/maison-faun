import XCTest

#if SWIFT_PACKAGE
    @testable import PurlBloomCore
#else
    @testable import PurlBloom
#endif

final class UpgradeTests: XCTestCase {
    var cal: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Australia/Adelaide")!
        return cal
    }
    func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }
    func testTwoDifferentChartsAndTintedCells() {
        let w = 620
        let h = 760
        var rgba = [UInt8](repeating: 255, count: w * h * 4)
        func grid(_ x: Int, _ y: Int, _ c: Int, _ r: Int, _ size: Int, _ ink: UInt8) {
            for j in 0...r * size {
                for i in 0...c * size {
                    let n = 4 * ((j + y) * w + i + x)
                    let fill: UInt8 = (i / size + j / size) % 2 == 0 ? 225 : 255
                    for k in 0..<3 { rgba[n + k] = i % size == 0 || j % size == 0 ? ink : fill }
                }
            }
        }
        grid(60, 55, 17, 4, 21, 24)
        grid(65, 284, 12, 4, 29, 160)
        let match = GridFinder.find(ChartRaster(width: w, height: h, rgba: rgba))
        XCTAssertEqual(match.map(\.columns), [17, 12])
        XCTAssertEqual(match.map(\.rows), [4, 4])
        XCTAssertEqual(match.first?.crop.top ?? 0, 55 / Double(h), accuracy: 0.001)
    }
    func testStackedChartsWithIdenticalWidthAndGapThatLooksLikeALine() {
        let w = 320
        let h = 470
        var rgba = [UInt8](repeating: 255, count: w * h * 4)
        for (top, count) in [(30, 4), (230, 8)] {
            for y in 0...count * 20 {
                for x in 0...240 where x % 20 == 0 || y % 20 == 0 {
                    let k = 4 * ((top + y) * w + x + 24)
                    for n in 0..<3 { rgba[k + n] = 60 }
                }
            }
        }
        let image = ChartRaster(width: w, height: h, rgba: rgba)
        let matches = GridFinder.find(image)
        XCTAssertEqual(matches.map(\.rows), [4, 8])
        XCTAssertFalse(matches.contains(where: { GridFinder.extendsOutside($0, in: image) }))
        let partial = DetectedGrid(
            rows: 3, columns: 12,
            crop: ChartCrop(left: 24 / Double(w), top: 30 / Double(h), width: 240 / Double(w), height: 60 / Double(h)))
        XCTAssertTrue(GridFinder.extendsOutside(partial, in: image))
    }
    func testMissingColumnsOnEitherSideNeedEdgeReview() throws {
        let w = 201, h = 121
        var pixels = [UInt8](repeating: 255, count: w * h * 4)
        for y in 20...100 {
            for x in 20...180 where x % 20 == 0 || y % 20 == 0 {
                for k in 0..<3 { pixels[(y * w + x) * 4 + k] = 0 }
            }
        }
        let image = ChartRaster(width: w, height: h, rgba: pixels)
        let entire = try XCTUnwrap(GridFinder.find(image).first)
        XCTAssertFalse(GridFinder.extendsOutside(entire, in: image))
        for left in [20.0, 40.0] {
            let crop = ChartCrop(left: left / Double(w), top: 20 / Double(h),
                                 width: 140 / Double(w), height: 80 / Double(h))
            XCTAssertTrue(GridFinder.extendsOutside(DetectedGrid(rows: 4, columns: 7, crop: crop), in: image))
        }
    }

    func testMixedRoundAndFlatPatternsUseLocalDirections() {
        let grid = DetectedGrid(rows: 8, columns: 8, crop: ChartCrop())
        var scan = PatternScan(pages: [
            PatternPage(number: 1, text: "Body\nRnd. 1: Knit", usedOCR: true),
            PatternPage(number: 2, text: "Sleeves worked flat.\nRow 1: Knit", usedOCR: false),
            PatternPage(number: 3, text: "Charts", usedOCR: false)
        ], proposals: [
            ChartProposal(page: 1, title: "A", grid: grid),
            ChartProposal(page: 2, title: "B", grid: grid),
            ChartProposal(page: 3, title: "C in the round", grid: grid),
            ChartProposal(page: 3, title: "D", grid: grid)
        ])
        scan.suggestDirections()
        XCTAssertEqual(scan.proposals.map(\.direction), [.round, .flatRight, .round, .flatRight])
        XCTAssertEqual(scan.warnings.count, 1)
        XCTAssertTrue(scan.warnings[0].contains("D on page 3"))
    }

    func testUndoClearsOnlyTheReversedRowNoteAndNoOpKeepsLastTap() throws {
        var project = KnittingProject(name: "Hat")
        project.counters[0].rowNotes = [RowNote(row: 1, text: "First", repeatEvery: 1)]
        project.counters[1].rowNotes = [RowNote(row: 1, text: "Other")]
        var data = AppData(projects: [project])
        let id = project.counters[0].id
        try data.countFromControl(projectID: project.id, counterID: project.counters[1].id, delta: 1)
        try data.countFromControl(projectID: project.id, counterID: id, delta: 1)
        try data.countFromControl(projectID: project.id, counterID: id, delta: 1)
        try data.countFromControl(projectID: project.id, counterID: id, delta: -1)
        XCTAssertEqual(data.pendingReminders?.map(\.text), ["Other", "First"])
        XCTAssertEqual(data.rowEvents?.count, 1)
        try data.countFromControl(projectID: project.id, counterID: id, delta: -1)
        XCTAssertEqual(data.pendingReminders?.map(\.text), ["Other"])
        let after = data
        try data.countFromControl(projectID: project.id, counterID: id, delta: -1)
        XCTAssertEqual(data, after)
    }

    func testCompletedSectionRejectsAStaleUndo() throws {
        var step = GuideStep(title: "Rib", instruction: "Knit", pageNumber: 1, rowsWorked: 2)
        step.isComplete = true
        var p = KnittingProject(name: "Hat")
        p.pattern = PatternGuide(filename: "hat.pdf", displayName: "Hat", pages: [], steps: [step], warnings: [])
        p.openGuide()
        var data = AppData(projects: [p])
        XCTAssertThrowsError(try data.countFromControl(projectID: p.id, counterID: p.counters[0].id, delta: -1))
        XCTAssertEqual(data.projects[0].pattern?.active, step)
        XCTAssertNil(data.rowEvents)
    }

    func testSameLineChartsAndCaptionPosition() {
        let left = DetectedGrid(rows: 3, columns: 5, crop: ChartCrop(left: 0.1, top: 0.3, width: 0.3, height: 0.18))
        let right = DetectedGrid(rows: 8, columns: 6, crop: ChartCrop(left: 0.58, top: 0.3, width: 0.3, height: 0.4))
        let page = PatternPage(number: 6, text: "", usedOCR: true)
        let labels = [
            LocatedText(text: "Chart B – Rose", bounds: ChartCrop(left: 0.57, top: 0.25, width: 0.3, height: 0.02)),
            LocatedText(
                text: "Chart A – Wavy edge", bounds: ChartCrop(left: 0.09, top: 0.25, width: 0.3, height: 0.02)),
        ]
        let matches = PatternPlan.proposals(grids: [left, right], page: page, lines: labels, offset: 0)
        XCTAssertEqual(matches.map(\.title), ["Chart A – Wavy edge", "Chart B – Rose"])
        XCTAssertEqual(matches.first?.page, 6)
    }
    func testPatternInOrder() {
        let a = KnittingChart(name: "Chart A – Wavy edge (Feather and fan)", rows: 4, columns: 17)
        let b = KnittingChart(name: "Chart B – Zigzag", rows: 4, columns: 12)
        let page = PatternPage(
            number: 1,
            text:
                "Primrose Sweater\nBODY\nCast on 170 sts.\nNeckline ribbing\nWork 6 rounds.\nYoke\nFollow Chart A twice.\nWork Chart B once.\nFinishing\nWeave in ends.",
            usedOCR: true)
        let plan = PatternPlan.make(pages: [page], charts: [a, b])
        XCTAssertEqual(PatternPlan.patternTitle(page, fallback: "File"), "Primrose Sweater")
        XCTAssertEqual(
            plan.steps.map(\.title), ["Cast on", "Neckline ribbing", "Yoke", "Chart B – Zigzag", "Finishing"])
        XCTAssertEqual(plan.steps.first?.castOn?.target, 170)
        XCTAssertEqual(plan.steps.compactMap(\.chartID), [a.id, b.id])
        XCTAssertEqual(plan.steps.compactMap(\.rowGoal), [6])
        XCTAssertEqual(plan.steps.compactMap(\.chartPasses), [2, 1])
        XCTAssertEqual(PatternPlan.matchingChart("Work the Wave Edge pattern", charts: [a, b])?.id, a.id)
        XCTAssertNil(PatternPlan.matchingChart("Chart C", charts: [a]))
        XCTAssertEqual(PatternPlan.rowText("Row 1: K2.\nRows 2–4: Purl.", row: 3), "Purl.")
    }
    func testHorizontalMotifsDoNotMultiplyRows() {
        XCTAssertEqual(PatternPlan.repeats("Repeat Chart B 8 times around the yoke."), 1)
        XCTAssertEqual(PatternPlan.repeats("Work chart A twice across each row."), 1)
        XCTAssertEqual(PatternPlan.repeats("Work chart A 6 times around and twice vertically."), 2)
        XCTAssertEqual(PatternPlan.repeats("Repeat Chart A 4 times in height."), 4)
        XCTAssertEqual(PatternPlan.repeats("Follow the Wave Edge pattern three times."), 3)
    }
    func testChartStartsAfterPlainRoundsAndEndsAtNextSectionOfWork() {
        let c = KnittingChart(name: "Chart B – Hearts", rows: 8, columns: 12)
        let instructions = "YOKE\nKnit 4 rounds. From round 5, follow Chart B twice. Then knit 3 plain rounds."
        let page = PatternPage(number: 1, text: instructions, usedOCR: true)
        let steps = PatternPlan.make(pages: [page], charts: [c]).steps
        XCTAssertEqual(steps.map(\.rowGoal), [4, nil, 3])
        XCTAssertEqual(steps.map(\.chartID), [nil, c.id, nil])
        XCTAssertEqual(steps.map(\.chartPasses), [nil, 2, nil])
    }
    func testMultipleSizesRemainOpen() {
        XCTAssertNil(PatternPlan.castCount("Cast on 96 (104, 112) stitches."))
        XCTAssertNil(PatternPlan.castCount("CO 60/72 sts."))
        XCTAssertEqual(PatternPlan.castCount("With yarn A, CO 97 sts."), 97)
        var count = CastOn(target: 97)
        count.add(-10)
        count.add(10)
        count.add(5)
        count.add(-1)
        XCTAssertEqual(count.count, 14)
    }
    func testRowsFollowRepeatAndNeverDoubleCount() throws {
        let c = KnittingChart(name: "Chart A", rows: 2, columns: 4)
        let step = GuideStep(title: "Yoke", instruction: "Chart A", pageNumber: 1, chartID: c.id, chartPasses: 2)
        var p = KnittingProject(name: "Lace")
        p.pattern = PatternGuide(filename: "a.pdf", displayName: "A", pages: [], steps: [step], warnings: [])
        p.charts = [c]
        var d = AppData(projects: [p])
        for _ in 0..<2 { try d.workRow(projectID: p.id, stepID: step.id, delta: 1) }
        let visible = d.projects[0].pattern?.active?.displayChart(in: [c])
        XCTAssertEqual(visible?.currentRow, 1)
        XCTAssertEqual(visible?.repeatNumber, 2)
        for _ in 0..<4 { try d.workRow(projectID: p.id, stepID: step.id, delta: 1) }
        XCTAssertEqual(d.projects[0].counters.first?.value, 4)
        XCTAssertTrue(d.projects[0].pattern!.active!.displayChart(in: [c])!.finished)
        try d.workRow(projectID: p.id, stepID: step.id, delta: -1)
        XCTAssertEqual(d.rowEvents?.reduce(0) { $0 + $1.delta }, 3)
        XCTAssertEqual(d.projects[0].counters.first?.value, 3)
        XCTAssertEqual(d.projects[0].pattern?.active?.displayChart(in: [c])?.currentRow, 2)
        let restored = try JSONDecoder().decode(AppData.self, from: JSONEncoder().encode(d))
        try restored.validate()
        XCTAssertEqual(restored, d)
    }
    func testActivitySpansMidnightAndFiltersToOneProject() {
        let s = date("2026-09-30T14:00:00Z")
        let e = s.addingTimeInterval(3600)
        let a = UUID()
        let b = UUID()
        var data = AppData(sessions: [KnittingSession(projectID: a, start: s, end: e)])
        data.logRows(projectID: a, sourceID: a, delta: 1, at: s)
        data.logRows(projectID: b, sourceID: b, delta: 1, at: e)
        let sep = ActivityReport(data: data, period: .month, date: s, now: e, calendar: cal)
        let oct = ActivityReport(data: data, period: .day, date: e, now: e, calendar: cal)
        XCTAssertEqual(sep.seconds, 1800)
        XCTAssertEqual(oct.seconds, 1800)
        XCTAssertEqual(oct.projects, 2)
        let week = ActivityReport(data: data, period: .week, date: s, projectID: a, now: e, calendar: cal)
        XCTAssertEqual(week.seconds, 3600)
        XCTAssertEqual(week.days, 2)
        XCTAssertEqual(data.activeDays(projectID: a, now: e, calendar: cal), 2)
        XCTAssertEqual(week.rows, 1)
        XCTAssertEqual(week.sessions, 1)
        XCTAssertEqual(week.buckets.count, 7)
    }
    func testAdelaideDaylightSavingHours() {
        let start = date("2026-10-04T05:00:00Z")
        XCTAssertEqual(ActivityReport(data: AppData(), period: .day, date: start, calendar: cal).buckets.count, 23)
        XCTAssertEqual(
            ActivityReport(data: AppData(), period: .day, date: date("2026-04-05T05:00:00Z"), calendar: cal).buckets
                .count, 25)
    }
    func testForgottenTimerCorrectionPreservesRowsAndEarlierHours() throws {
        let now = Date()
        var p = KnittingProject(name: "Rib")
        p.clock.accumulated = 7500
        p.counters[0].value = 51
        let last = KnittingSession(projectID: p.id, start: now.addingTimeInterval(-7200), end: now)
        var data = AppData(projects: [p], sessions: [last])
        var short = last
        short.end = short.start.addingTimeInterval(300)
        try data.correct(last, replacement: short)
        XCTAssertEqual(data.projects[0].clock.accumulated, 600)
        XCTAssertThrowsError(try data.correct(last, replacement: nil))
        try data.correct(short, replacement: nil)
        XCTAssertEqual(data.projects[0].clock.accumulated, 300)
        XCTAssertEqual(data.projects[0].counters[0].value, 51)
        XCTAssertNil(data.latestSession(for: p.id))
    }
    func testLinkedControlAndGuideUseOneRowEvent() throws {
        var p = KnittingProject(name: "Linked")
        p.linkRowsToGuide = true
        let step = GuideStep(title: "Rib", instruction: "K1, p1", pageNumber: 1, rowGoal: 1)
        p.pattern = PatternGuide(filename: "k.pdf", displayName: "Guide", pages: [], steps: [step], warnings: [])
        var d = AppData(projects: [p])
        let s = date("2026-09-30T14:00:00Z")
        let e = s.addingTimeInterval(3600)
        try d.countFromControl(projectID: p.id, counterID: p.counters[0].id, delta: 1, now: s)
        XCTAssertEqual(d.projects[0].pattern?.active?.rowsWorked, 1)
        XCTAssertThrowsError(try d.countFromControl(projectID: p.id, counterID: p.counters[0].id, delta: 1, now: s))
        try d.countFromControl(projectID: p.id, counterID: p.counters[1].id, delta: 1, now: s)
        XCTAssertEqual(d.rowEvents?.count, 1)
        try d.workRow(projectID: p.id, stepID: step.id, delta: -1, at: e)
        XCTAssertEqual(d.projects[0].counters[0].value, 0)
        XCTAssertEqual(d.projects[0].counters[1].value, 1)
        XCTAssertEqual(ActivityReport(data: d, period: .month, date: s, now: e, calendar: cal).rows, 0)
        XCTAssertEqual(d.rowEvents?.count, 0)
    }
    func testChartWithoutTextStillGetsSection() {
        let chart = KnittingChart(name: "Chart A")
        let plan = PatternPlan.make(pages: [PatternPage(number: 1, text: "", usedOCR: true)], charts: [chart])
        XCTAssertEqual(plan.steps.first?.chartID, chart.id)
    }
}

#if canImport(UIKit) && !SWIFT_PACKAGE
    import UIKit
    import SwiftUI
    import PDFKit

    final class PhoneIntegrationTests: XCTestCase {
        @MainActor func testWrittenImportThroughApplePDFKit() throws {
            let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
            defer { try? FileManager.default.removeItem(at: file) }
            let pages = [
                "Sizes: S (M) L\nBODY\nRow 1 (Right side): Slip 2 (3) 4,\n",
                "knit to marker.\nRow 2: Turn.\nRepeat rows 1 and 2 twice more.\nBind off."
            ]
            let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 500, height: 640))
            try renderer.writePDF(to: file) { context in
                for page in pages {
                    context.beginPage()
                    (page as NSString).draw(in: CGRect(x: 32, y: 40, width: 430, height: 550),
                                            withAttributes: [.font: UIFont.systemFont(ofSize: 15)])
                }
            }
            let scan = try PDFScanner.scan(url: file, title: "Sample", forceOCR: false) { _, _ in }
            var sizing = PatternSizing.suggested(scan.pages)
            sizing.selection = "M"
            let draft = PatternPlan.make(pages: scan.pages, charts: [])
            let step = try XCTUnwrap(draft.steps.first)
            XCTAssertEqual(step.rowGoal, 6)
            XCTAssertEqual(PatternPlan.rowText(sizing.render(step.instruction), row: 1), "Slip 3, knit to marker.")
            XCTAssertEqual(draft.steps.last?.instruction, "Bind off.")
        }

        func testBundledPatternThroughAppleRendererAndVision() throws {
            let url = try XCTUnwrap(Bundle.main.url(forResource: "Blossom-Sampler", withExtension: "pdf"))
            let scan = try PDFScanner.scan(url: url, title: "Sampler", forceOCR: false) { _, _ in }
            XCTAssertEqual(scan.pages.count, 2)
            let charts = scan.proposals.filter { $0.page == 2 }.map { $0.chart(filename: nil) }
            XCTAssertEqual(charts.map(\.columns), [12, 12])
            XCTAssertEqual(charts.map(\.rows), [4, 8])
            XCTAssertEqual(charts.map { $0.colourwork ?? false }, [false, true], "Pink dots are stitches, filled squares are colours")
            let draft = PatternPlan.make(pages: scan.pages, charts: charts)
            XCTAssertEqual(draft.steps.first?.castOn?.target, 24)
            XCTAssertEqual(draft.steps.compactMap(\.chartID), charts.map(\.id))
        }
        @MainActor func testStoryResolutionAndTransparency() throws {
            XCTAssertNotNil(UIImage(named: "Fawn"))
            XCTAssertNotNil(UIImage(named: "Garden"))
            let story = StoryArtwork(
                title: "Blossom Sampler", period: "December", duration: "1h 23m",
                rows: 24, days: 2, background: nil, transparent: true, fawn: true)
            let renderer = ImageRenderer(content: story)
            renderer.scale = 3
            renderer.isOpaque = false
            let cg = try XCTUnwrap(renderer.uiImage?.cgImage)
            XCTAssertEqual(cg.width, 1080)
            XCTAssertEqual(cg.height, 1920)
            XCTAssertNotEqual(cg.alphaInfo, .none)
        }
    }
#endif

extension UpgradeTests {
    func testPhoneInstructionsAndCompletion() throws {
        var p = KnittingProject(name: "Faun")
        let step = GuideStep(title: "Body", instruction: "Row 24: Knit\nRow 25: K5, increase, K6 and repeat", pageNumber: 1, rowsWorked: 23)
        p.pattern = PatternGuide(filename: "k.pdf", displayName: "Guide", pages: [], steps: [step], warnings: [])
        p.counters[0].value = 23
        p.selectedCounterID = p.counters[1].id
        var d = AppData(projects: [p])
        try d.workRow(projectID: p.id, stepID: step.id, delta: 1)
        XCTAssertEqual(d.projects[0].selectedCounter?.value, 24)
        XCTAssertEqual(d.projects[0].liveRow, "Row 25 · K5, increase, K6 and repeat")
        try d.countFromControl(projectID: p.id, counterID: p.counters[0].id, delta: -1)
        XCTAssertEqual(d.projects[0].liveRow, "Row 24 · Knit")
        d.projects[0].setFinished(true)
        XCTAssertThrowsError(try d.workRow(projectID: p.id, stepID: step.id, delta: 1))
        for c in p.counters {
            XCTAssertThrowsError(try d.countFromControl(projectID: p.id, counterID: c.id, delta: 1))
        }
        XCTAssertEqual(d.projects[0].counters[0].value, 23)
        d.projects[0].framing = CoverFraming(zoom: 2, x: -0.2, y: 0.6)
        let copy = try JSONDecoder().decode(AppData.self, from: JSONEncoder().encode(d))
        XCTAssertEqual(copy.projects[0].framing, d.projects[0].framing)
    }

    func testGuideCreatesMissingCounter() throws {
        var p = KnittingProject(name: "No counters")
        p.counters = []
        let step = GuideStep(title: "Rib", instruction: "K1, P1", pageNumber: 1)
        p.pattern = PatternGuide(filename: "k.pdf", displayName: "Guide", pages: [], steps: [step], warnings: [])
        var data = AppData(projects: [p])
        try data.workRow(projectID: p.id, stepID: step.id, delta: 1)
        XCTAssertEqual(data.projects[0].selectedCounter?.value, 1)
        XCTAssertEqual(data.rowEvents?.count, 1)
        XCTAssertEqual(data.projects[0].liveRow, "Row 2 · K1, P1")
    }

    func testWrittenColourRuns() {
        var c = KnittingChart(name: "Colour", rows: 1, columns: 10)
        c.cells = ["A","A","A","B","B","B","B","A","A","A"]
        XCTAssertEqual(c.writtenRow, "A K3, B K4, A K3")
        c.detectionReviewed = false
        XCTAssertNil(c.writtenRow)
    }
}

extension UpgradeTests {
    func testBettyYokeRestoresCurrentRowAndLiveInstruction() throws {
        var p = KnittingProject(name: "Betty slipover")
        p.counters = [
            RowCounter(name: "Neck and slit", value: 12, countsTowardStatistics: true),
            RowCounter(name: "Yoke", value: 27, countsTowardStatistics: false),
            RowCounter(name: "Repeats", value: 3, countsTowardStatistics: false)
        ]
        let neck = GuideStep(title: "Neck and slit", instruction: "K", pageNumber: 1)
        let step = GuideStep(title: " YOKE ", instruction: "Row 25: Knit.\nRow 27: K5, increase, K6\nRow 28: Purl", pageNumber: 2, rowsWorked: 24)
        p.pattern = PatternGuide(filename: "k.pdf", displayName: "Guide", pages: [], steps: [neck, step], warnings: [], activeStepID: step.id)
        p.selectedCounterID = p.counters[1].id
        p.alignGuide(select: true)
        XCTAssertEqual(p.guideRow, 27)
        XCTAssertEqual(p.displayCount, 27)
        XCTAssertEqual(p.liveRow, "Row 27 · K5, increase, K6")
        var data = AppData(projects: [p])
        try data.countFromControl(projectID: p.id, counterID: p.counters[1].id, delta: 1)
        XCTAssertEqual(data.projects[0].liveRow, "Row 28 · Purl")
        XCTAssertEqual(data.projects[0].displayCount, 28)
        XCTAssertEqual(data.projects[0].counters.map(\.value), [12,28,3])
        XCTAssertEqual(data.rowEvents?.count, 1)
        try data.workRow(projectID: p.id, stepID: step.id, delta: -1)
        XCTAssertEqual(data.projects[0].displayCount, 27)
        XCTAssertEqual(data.rowEvents?.count, 0)
        var restored = try JSONDecoder().decode(AppData.self, from: JSONEncoder().encode(data))
        restored.projects[0].alignGuide(select: true)
        XCTAssertEqual(restored.projects[0].liveRow, p.liveRow)
        restored.projects[0].chooseCounter(p.counters[0].id)
        XCTAssertEqual(restored.projects[0].guideRow, 12)
        restored.projects[0].chooseCounter(p.counters[1].id)
        XCTAssertEqual(restored.projects[0].guideRow, 27)
    }
}

extension UpgradeTests {
    func testChartTracksMatchedCounterThroughRepeatAndUndo() throws {
        var chart = KnittingChart(name: "Dots", rows: 2, columns: 3)
        chart.cells = ["A", "A", "B", "B", "B", "B"]
        chart.direction = .round
        chart.detectionReviewed = true
        var p = KnittingProject(name: "Dots")
        p.charts = [chart]
        let step = GuideStep(title: "Border", instruction: "Follow chart", pageNumber: 1,
            chartID: chart.id, chartPasses: 2, rowsWorked: 0)
        p.pattern = PatternGuide(filename: "k.pdf", displayName: "Sample", pages: [], steps: [step], warnings: [])
        p.counters = [RowCounter(name: "Border", value: 2)]
        p.alignGuide(select: true)
        XCTAssertEqual(p.liveRow, "Repeat 1 of 2, row 2 · B K3")
        var data = AppData(projects: [p])
        try data.workRow(projectID: p.id, stepID: step.id, delta: 1)
        let active = data.projects[0].pattern?.active?.displayChart(in: [chart])
        XCTAssertEqual(active?.currentRow, 1)
        XCTAssertEqual(active?.repeatNumber, 2)
        XCTAssertEqual(data.projects[0].liveRow, "Repeat 2 of 2, row 1 · B K1, A K2")
        let id = p.counters[0].id
        try data.countFromControl(projectID: p.id, counterID: id, delta: 1)
        XCTAssertEqual(data.projects[0].liveRow, "Repeat 2 of 2, row 2 · B K3")
        try data.countFromControl(projectID: p.id, counterID: id, delta: 1)
        XCTAssertTrue(data.projects[0].sectionAtEnd)
        XCTAssertEqual(data.projects[0].displayCount, 4)
        XCTAssertThrowsError(try data.countFromControl(projectID: p.id, counterID: id, delta: 1))
        try data.countFromControl(projectID: p.id, counterID: id, delta: -1)
        XCTAssertEqual(data.projects[0].liveRow, "Repeat 2 of 2, row 2 · B K3")
        XCTAssertEqual(data.rowEvents?.count, 2)
    }

    func testManualBindingSurvivesRenameAndReorder() throws {
        var p = KnittingProject(name: "Manual")
        p.counters[1].value = 7
        let step = GuideStep(title: "Front", instruction: "Rows 1-8: K", pageNumber: 1,
            sectionCounterID: p.counters[1].id)
        p.pattern = PatternGuide(filename: "k.pdf", displayName: "Sample", pages: [], steps: [step], warnings: [])
        p.alignGuide(select: true)
        p.counters[1].name = "Bodice"
        p.counters.reverse()
        p.alignGuide(select: true)
        XCTAssertEqual(p.liveRow, "Row 7 · K")
        XCTAssertEqual(p.guideCounter?.name, "Bodice")
        p.counters[0].value = 4
        p.alignGuide(select: false)
        XCTAssertEqual(p.liveRow, "Row 4 · K")
        p.linkRowsToGuide = false
        var d = AppData(projects: [p])
        try d.countFromControl(projectID: p.id, counterID: p.counters[0].id, delta: 1)
        XCTAssertEqual(d.projects[0].guideRow, 4)
        XCTAssertNil(d.projects[0].liveRow)
    }
}

final class RecoveryTests: XCTestCase {
    func testDeletedBackupAndLibraryPrivacy() throws {
        let step = GuideStep(title: "Body", instruction: "Knit", pageNumber: 1, rowsWorked: 4, checkpoint: 3)
        let point = CGPoint(x: 0.25, y: 0.75)
        let ink = try JSONEncoder().encode([PatternStroke(tool: 1, points: [.zero, point, CGPoint(x: 1, y: 1)])])
        let guide = PatternGuide(filename: "test.pdf", displayName: "Test", pages: [], steps: [step], warnings: [], pageInk: [1: ink])
        var shelf = SavedPattern(title: "Test", filename: guide.filename)
        shelf.keep(guide, charts: [])
        let fresh = try XCTUnwrap(shelf.copyForProject())
        XCTAssertNil(fresh.guide.pageInk)
        XCTAssertNil(fresh.guide.steps.first?.checkpoint)
        let p = KnittingProject(name: "Test", pattern: guide, coverFilename: "front.jpg")
        var state = AppData(projects: [p])
        state.putAside(p.id)
        var backup = PurlBackup(data: try state.backupSnapshot(at: Date()), pdfs: ["test.pdf": Data("%PDF-".utf8)])
        XCTAssertThrowsError(try backup.prepareForRestore())
        backup.media = ["front.jpg": Data([1])]
        var copy = try JSONDecoder().decode(PurlBackup.self, from: JSONEncoder().encode(backup))
        try copy.prepareForRestore()
        let saved = try XCTUnwrap(copy.data.deletedProjects?.first?.pattern?.pageInk?[1])
        XCTAssertEqual(try JSONDecoder().decode([PatternStroke].self, from: saved).first?.line.count, 2)
        let size = CGSize(width: 400, height: 600)
        XCTAssertEqual(PatternStroke.pagePoint(point, rotation: 90, size: size), CGPoint(x: 300, y: 150))
        XCTAssertEqual(PatternStroke.pagePoint(point, rotation: 0, size: size), CGPoint(x: 100, y: 150))
    }
    func testSharedCounterAndRewind() throws {
        let a = RowCounter(name: "Left sleeve"), b = RowCounter(name: "Right sleeve")
        let left = GuideStep(title: a.name, instruction: "Knit", pageNumber: 1, rowGoal: 30)
        let right = GuideStep(title: b.name, instruction: "Knit", pageNumber: 1, rowGoal: 30)
        let guide = PatternGuide(filename: "sample.pdf", displayName: "Sample", pages: [], steps: [left,right], warnings: [], activeStepID: left.id)
        let p = KnittingProject(name: "Sweater", counters: [a,b], selectedCounterID: a.id, pattern: guide)
        var state = AppData(projects: [p])
        for _ in 0..<5 {
            try state.countFromControl(projectID: p.id, counterID: a.id, delta: 1)
            state.projects[0].alignGuide(select: false)
        }
        state.projects[0].pattern!.activeStepID = right.id
        state.projects[0].alignGuide(select: true, newSection: true)
        state.projects[0].linkGuide(to: a.id)
        state.projects[0].pattern!.activeStepID = left.id
        state.projects[0].alignGuide(select: true, newSection: true)
        XCTAssertEqual(state.projects[0].guideRow, 6)
        let chart = KnittingChart(name: "Lace", rows: 3, columns: 4)
        state.projects[0].charts = [chart]
        state.projects[0].pattern!.steps[0].chartID = chart.id
        state.projects[0].pattern!.steps[0].chartPasses = 3
        state.pendingReminders = [3,5].map { RowReminder(projectID: p.id, counterID: a.id, counterName: a.name, row: $0, text: "Check") }
        state.projects[0].pattern!.steps[0].checkpoint = 2
        try state.rewind(projectID: p.id, section: left.id, from: 5, to: 2)
        XCTAssertEqual(state.projects[0].guideRow, 3)
        XCTAssertEqual(state.projects[0].pattern?.active?.displayChart(in: [chart])?.currentRow, 3)
        XCTAssertEqual(state.pendingReminders?.map(\.row), [3])
        XCTAssertEqual(state.rowEvents?.count, 2)
        XCTAssertThrowsError(try state.rewind(projectID: p.id, section: left.id, from: 5, to: 0))
        state.putAside(p.id)
        let recovered = try JSONDecoder().decode(AppData.self, from: JSONEncoder().encode(state))
        XCTAssertTrue(recovered.projects.isEmpty)
        XCTAssertEqual(recovered.deletedProjects?.first?.pattern?.steps.first?.checkpoint, 2)
        XCTAssertTrue(recovered.allPatternFiles.contains("sample.pdf"))
    }
}

final class WrittenGuideTests: XCTestCase {
    private func read(_ text: [String], charts: [KnittingChart] = []) -> [GuideStep] {
        let pages = text.enumerated().map { PatternPage(number: $0.offset + 1, text: $0.element, usedOCR: false) }
        return PatternPlan.make(pages: pages, charts: charts).steps
    }

    func testSideLabelsAndExplicitSets() {
        for name in ["Row", "Round", "Rnd."] {
            for side in ["(RS)", "(WS)", "(Right Side)", "[Wrong side]", "right-side"] {
                XCTAssertEqual(PatternPlan.rowText("\(name) 1 \(side): Slip marker.", row: 1), "Slip marker.")
            }
        }
        for dash in ["-", "–", "—", " to ", " through "] {
            let text = "Rows 1\(dash)4 (WS): Slip."
            XCTAssertEqual(PatternPlan.rowText(text, row: 3), "Slip.")
            XCTAssertEqual(WorkWording.targets(text, chart: false).rowGoal, 4)
        }
        for list in ["1, 3", "1 and 3", "1 & 3"] {
            let text = "Rows \(list): Slip."
            XCTAssertNil(PatternPlan.rowText(text, row: 2))
            XCTAssertNil(WorkWording.targets(text, chart: false).rowGoal)
        }
        XCTAssertNil(PatternPlan.rowText("Rows 1–3: A\nRow 2: B", row: 2))
        XCTAssertNil(PatternPlan.rowText("Rows 5–2: A", row: 3))
        XCTAssertNil(PatternPlan.rowText("Row 1 (3) 5: A", row: 1))
    }

    func testSetupOrdinalRepeatsAndNewSequence() throws {
        let steps = read(["CUFF\nPick up 30 sts.\nWork 3 rows in garter stitch.\n4th row (WS): A\n5th row (RS): B\nRepeat rows 4 and 5 twice more.\nAfter repeat, turn.\n1st row: C\n2nd row: D\nRepeat rows 1–2 three times.\nBind off."])
        let first = try XCTUnwrap(steps.first { $0.rowRepeat?.first == 4 })
        XCTAssertEqual(first.rowGoal, 9)
        let second = try XCTUnwrap(steps.first { $0.rowRepeat?.first == 1 })
        XCTAssertEqual(second.rowGoal, 6)
        XCTAssertEqual(steps.last?.instruction, "Bind off.")
        XCTAssertTrue(steps.contains { $0.instruction.contains("After repeat") && $0.rowRepeat == nil })
        var p = KnittingProject(name: "Sample")
        p.pattern = PatternGuide(filename: "x.pdf", displayName: "Sample", pages: [], steps: steps, warnings: [], activeStepID: first.id)
        var data = AppData(projects: [p])
        for expected in Array(repeating: "Work 3 rows in garter stitch.", count: 3) + ["A", "B", "A", "B", "A", "B"] {
            XCTAssertEqual(data.projects[0].currentInstruction, expected)
            try data.workRow(projectID: p.id, stepID: first.id, delta: 1)
        }
        XCTAssertTrue(data.projects[0].sectionAtEnd)
        data.projects[0].pattern?.activeStepID = second.id
        XCTAssertEqual(data.projects[0].currentInstruction, "C")
    }

    func testRepeatedBlocksAndPageBoundary() throws {
        let steps = read(["Leaflet\nBODY\nRow 1 (Right Side): Slip 2,\nPage 1", "Leaflet\nknit 3 together.\nRow 2: B\nRow 1: C\nRow 2: D\nCast off.\nPage 2"])
        XCTAssertEqual(steps.count, 3)
        XCTAssertEqual(PatternPlan.rowText(steps[0].instruction, row: 1), "Slip 2, knit 3 together.")
        XCTAssertEqual(steps.compactMap(\.rowGoal), [2, 2])
        XCTAssertEqual(steps[1].pageNumber, 2)
        XCTAssertEqual(PatternPlan.rowText(steps[1].instruction, row: 1), "C")
    }

    func testChoiceOfSizeAndRepeatTotals() throws {
        let steps = read(["BODY\n*WS: Slip one\nRS: Work even*\nWork a total of 3 (4) 5 (6) 7 repeats\nCut thread."])
        let pair = try XCTUnwrap(steps.first { $0.instruction.hasPrefix("*WS") })
        XCTAssertNil(pair.rowGoal)
        for (index, name) in ["XS","S","M","L","XL"].enumerated() {
            let size = PatternSizing(order: "XS S M L XL", selection: name)
            let words = size.render(pair.instruction)
            XCTAssertEqual(WorkWording.targets(words, chart: false).rowGoal, 6 + index * 2)
            XCTAssertEqual(PatternPlan.rowText(words, row: 2), "RS: Work even*")
            let paths = "Prepare\nXS–S: A\nM–XL: B\nAll sizes: join."
            XCTAssertEqual(size.render(paths), "Prepare\n" + (index < 2 ? "XS–S: A" : "M–XL: B") + "\nAll sizes: join.")
            for uncertain in ["XS–M: A\nM–XL: B", "XS–S: A\nL–XL: B", "XS–S: A\nextra text\nM–XL: B"] {
                XCTAssertEqual(size.render(uncertain), uncertain)
            }
        }
    }

    func testChartFollowedByRowsAndUnlinkedIllustration() throws {
        let c = KnittingChart(name: "Chart Q", rows: 4, columns: 5)
        let steps = read(["BODY\nFollow Chart Q twice.\nRow 1: A\nRows 2–3: B\nBind off."], charts: [c])
        XCTAssertEqual(steps.first?.chartID, c.id)
        XCTAssertEqual(steps.compactMap(\.rowGoal), [3])
        XCTAssertNil(steps.first(where: { $0.rowGoal == 3 })?.chartID)
        var unknown = KnittingChart(name: "Chart 6", rows: 3, columns: 12)
        unknown.sourcePage = 1
        let both = read(["BODY\nRows 1–3: Knit."], charts: [unknown])
        XCTAssertTrue(both.last?.instruction.contains("already worked") == true)
    }

    func testSavedGuideRebuildIsReversible() throws {
        let text = "BODY\nRow 1 (Wrong Side): A\nRow 2: B\nCast off."
        var step = GuideStep(title: "Body", instruction: String(text.dropFirst(5)), pageNumber: 1, rowsWorked: 1, checkpoint: 1, rowGoal: 2)
        step.sectionCounterID = UUID()
        let old = PatternGuide(filename: "x.pdf", displayName: "Old", pages: [PatternPage(number: 1, text: text, usedOCR: false)], steps: [step], warnings: [], builderVersion: 6, pageInk: [1: Data([1])], activeStepID: step.id)
        let updated = try XCTUnwrap(old.improved(charts: []))
        XCTAssertEqual(updated.active?.id, step.id)
        XCTAssertEqual(updated.active?.sectionCounterID, step.sectionCounterID)
        XCTAssertEqual(updated.active?.rowsWorked, 1)
        XCTAssertEqual(updated.active?.checkpoint, 1)
        XCTAssertEqual(updated.pageInk, old.pageInk)
        XCTAssertEqual(updated.restoringPrevious()?.steps, old.steps)
    }
}

final class PatternSafetyTests: XCTestCase {
    func testCombinedGarmentSizes() {
        let pages = [PatternPage(number: 1, text: "Sizes\n(XXS) XS/S (M) L (XL) 2XL/3XL (4XL)", usedOCR: true)]
        var sizes = PatternSizing.suggested(pages)
        XCTAssertEqual(sizes.labels, ["XXS", "XS/S", "M", "L", "XL", "2XL/3XL", "4XL"])
        sizes.selection = "2XL/3XL"
        XCTAssertEqual(sizes.render("Cast on (10) 12 (14) 16 (18) 20 (22) sts."), "Cast on 20 sts.")
        XCTAssertEqual(PatternSizing(order: "S/M/L").labels, ["S","M","L"])
    }
    func testLateGuideAndBrokenHeaders() {
        var pages = (1...7).map { PatternPage(number: $0, text: "Introduction", usedOCR: true) }
        pages.append(PatternPage(number: 8, text: "Sizes: XS (S) M (L) XL (XXL)", usedOCR: true))
        XCTAssertEqual(PatternSizing.suggested(pages).labels.count, 6)
        pages[7].text = "Sizes: XS (S) M (L"
        XCTAssertTrue(PatternSizing.suggested(pages).labels.isEmpty)
    }
    func testBracesAndExplicitCountList() {
        let s = PatternSizing(order:"1 2 3 4 5",selection:"4")
        XCTAssertEqual(s.render("CO 20 (22, 24) {26, 28} sts"), "CO 26 sts")
        XCTAssertEqual(s.render("CO 20, 22, 24, 26, 28 stitches"), "CO 26 stitches")
        for text in ["CO 20, 22, 24 sts", "K1, 2, 3, 4, 5", "Rows 1, 2, 3, 4, 5", "CO 20, 22, 24, 26, 28, 30 sts"] {
            XCTAssertEqual(s.render(text), text)
        }
    }
    func testNeverChooseFirstAmbiguousNumber() {
        for phrase in ["CO 12 14 16 stitches", "Cast on 123§ 145’ 167!", "CO 55 {60, 65} sts",
                       "CO 1 extra st", "Cast on 1 more stitch", "CO 44, 46, 48 sts"] {
            XCTAssertNil(PatternPlan.castCount(phrase),phrase)
        }
        XCTAssertEqual(PatternPlan.castCount("Cast on 40 stitches."),40)
    }
    func testRowAndRange() {
        let text = "Row 1 is from the wrong side: Purl.\nRows 2–4: Knit."
        XCTAssertEqual(PatternPlan.rowText(text,row:1),"Purl.")
        XCTAssertEqual(PatternPlan.rowText(text,row:4),"Knit.")
        XCTAssertNil(PatternPlan.rowText(text,row:5))
        XCTAssertNil(PatternPlan.rowText("Row 1: K2\nRow 1: P2",row:1))
    }
    func testWrapAndRepeatCount() {
        let pages = [PatternPage(number: 1, text: "Body\nRow 1: K2,", usedOCR: true),
                     PatternPage(number: 2, text: "purl to end.\nRow 2: Purl.\nRepeat rows 1 and 2 twice more.", usedOCR: true)]
        let steps = PatternPlan.make(pages: pages, charts: []).steps
        XCTAssertEqual(steps.first?.rowGoal,6)
        XCTAssertEqual(PatternPlan.rowText(steps.first?.instruction ?? "",row:1),"K2, purl to end.")
    }

    func testBrokenSizesAcrossLinesAndUnrelatedText() {
        func labels(_ input: String) -> [String] {
            PatternSizing.suggested([PatternPage(number: 7, text: input, usedOCR: true)]).labels
        }
        XCTAssertEqual(labels("Sizes: XS (S) M (L\n) XL (XXL)"), ["XS","S","M","L","XL","XXL"])
        XCTAssertEqual(labels("Sizes: XS (S) M (L\nmeasurements\n) XL (XXL)"), [])
        XCTAssertEqual(labels("Sizes: XS ) M ( L"), [])
        XCTAssertEqual(labels("Size 3 4"), [])
        XCTAssertEqual(labels("Sizes: S M M"), [])
    }

    func testGuideKeepsTheCompleteChoiceUntilASizeIsSelected() throws {
        let pages = [PatternPage(number: 1, text: "BODY\nWith blue yarn, CO 40 (42, 44,\n46) {48, 50} sts.\nKnit one round.", usedOCR: false)]
        let draft = PatternPlan.make(pages: pages, charts: [])
        let step = try XCTUnwrap(draft.steps.first(where: { $0.castOn != nil }))
        XCTAssertNil(step.castOn?.target)
        for i in 1...6 {
            let sizing = PatternSizing(order: "1 2 3 4 5 6", selection: String(i))
            XCTAssertEqual(sizing.castTarget(step), 38 + 2*i)
        }
        XCTAssertNil(PatternSizing(order: "1 2 3 4 5 6").castTarget(step))
        XCTAssertNil(PatternSizing(order: "1 2 3 4", selection: "2").castTarget(step))
    }

    func testConflictingScansDoNotChangeTheSourceWithoutConfirmation() throws {
        let rect = ChartCrop(left: 0.1, top: 0.25, width: 0.4, height: 0.02)
        let base = LocatedText(text: "CO 20 24 28 stitches", bounds: rect)
        let other = LocatedText(text: "CO 20 22 24 26 28 stitches", bounds: rect)
        var scan = PatternScan()
        scan.pages = [PatternPage(number: 2, text: base.text + "\n" + base.text, usedOCR: true)]
        scan.reviews = ReadingAudit.checks(page: 2, lines: [base], retry: [other])
        let check = try XCTUnwrap(scan.reviews.first)
        XCTAssertEqual(check.other, other.text)
        XCTAssertEqual(scan.pendingCounts, 1)
        XCTAssertEqual(scan.pages.first?.text, base.text + "\n" + base.text)
        XCTAssertFalse(scan.confirmReading(check.id, text: "CO 20\nCO 18"))
        XCTAssertFalse(scan.confirmReading(check.id, text: " "))
        XCTAssertTrue(scan.confirmReading(check.id, text: other.text))
        XCTAssertEqual(scan.pendingCounts, 0)
        XCTAssertEqual(scan.pages.first?.text, other.text + "\n" + base.text)
        XCTAssertTrue(scan.confirmReading(check.id, text: base.text))
        XCTAssertEqual(scan.pages.first?.text, base.text + "\n" + base.text)
    }

    func testRejectOtherColumnsAndMergedRows() {
        let box = ChartCrop(left: 0.02, top: 0.1, width: 0.38, height: 0.02)
        let right = LocatedText(text: "K2", bounds: ChartCrop(left: 0.52, top: 0.1, width: 0.38, height: 0.02))
        let merged = LocatedText(text: "K2 P1", bounds: ChartCrop(left: 0, top: 0.1, width: 1, height: 0.02))
        let good = LocatedText(text: "P1", bounds: box)
        XCTAssertNil(ReadingAudit.aligned(box, [right, merged]))
        XCTAssertNil(ReadingAudit.aligned(box, [good, good]))
        XCTAssertEqual(ReadingAudit.aligned(box, [right, good])?.text, good.text)
    }

    func testReviewSymbolsAndCasts() {
        for text in ["Row 1: Ka, p2", "K7, MIL", "Row 1: pl, k5", "Al (= 18 purl)", "CO 20 22 sts", "Cast on 22§ 24’ 26!"] {
            let input = [LocatedText(text: text, bounds: ChartCrop())]
            XCTAssertTrue(ReadingAudit.shouldRetry(input), text)
            XCTAssertEqual(ReadingAudit.checks(page: 3, lines: input, retry: []).count, 1, text)
        }
        for text in ["Cast on 20 (22) 24 sts", "Round 2: K1, M1L, p1.", "Row 1: k2tog, yo, ssk.", "A1 (= 12 purl)"] {
            let input = [LocatedText(text: text, bounds: ChartCrop())]
            XCTAssertTrue(ReadingAudit.checks(page: 3, lines: input, retry: input).isEmpty, text)
        }
    }

    func testLightAndDarkTextBothSurviveOnTintedPaper() throws {
        let tones: [UInt8] = [205,205,205,205,205,210,60,249]
        let pixels = tones.flatMap { [$0, $0, $0, UInt8(255)] }
        let original = ChartRaster(width: 8, height: 1, rgba: pixels)
        let result = try XCTUnwrap(ReadingAudit.contrast(original))
        XCTAssertEqual(result, [255,255,255,255,255,255,0,0])
        XCTAssertEqual(original.rgba, pixels)
        XCTAssertNil(ReadingAudit.contrast(ChartRaster(width: 1, height: 1, rgba: [])))
    }

    func testFallbackSkipsDuplicatesAndSmallFragments() {
        let first = DetectedGrid(rows: 14, columns: 16, crop: ChartCrop(left: 0, top: 0.1, width: 0.8, height: 0.3))
        let second = DetectedGrid(rows: 12, columns: 20, crop: ChartCrop(left: 0, top: 0.55, width: 0.8, height: 0.3))
        let tiny = DetectedGrid(rows: 2, columns: 2, crop: ChartCrop())
        XCTAssertTrue(ReadingAudit.needsGridRetry(text: "Chart A\nChart B", current: [first]))
        XCTAssertFalse(ReadingAudit.needsGridRetry(text: "Knit every round.", current: []))
        XCTAssertEqual(ReadingAudit.extraGrids([first, tiny, second, second], beside: [first]), [second])
        XCTAssertEqual(ReadingAudit.extraGrids([tiny], beside: []), [])
    }

    func testExplicitShapingBalanceOnly() {
        let a = "Cast on 100 stitches. Increase 8 sts every second round 5 times. You now have "
        XCTAssertNil(StitchBalance.discrepancy(a + "140 sts."))
        XCTAssertTrue(StitchBalance.discrepancy(a + "148 sts.")?.contains("140") == true)
        XCTAssertNil(StitchBalance.discrepancy("Start with 72 sts. Decrease 2 sts 4 times. There are now 64 sts."))
        XCTAssertNil(StitchBalance.discrepancy("Start with 72 sts. Decrease 2 sts at each edge 4 times. There are now 64 sts."))
        XCTAssertNil(StitchBalance.discrepancy("Cast on 100 (104) sts. Increase 8 sts 5 times. You now have 148 sts."))
    }
}

#if canImport(UIKit) && !SWIFT_PACKAGE
extension PhoneIntegrationTests {
    @MainActor func testImageOnlyPatternWithVision() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        defer { try? FileManager.default.removeItem(at: file) }
        let bounds = CGRect(x: 0, y: 0, width: 660, height: 850)
        let image = UIGraphicsImageRenderer(bounds: bounds).image { context in
            UIColor.white.setFill()
            context.fill(bounds)
            let lines = ["BODY", "Cast on 48 stitches.", "Row 1: Knit.", "Row 2: Purl."]
            for (i, text) in lines.enumerated() {
                (text as NSString).draw(at: CGPoint(x: 44, y: CGFloat(72 + i*68)),
                    withAttributes: [.font: UIFont.systemFont(ofSize: 29), .foregroundColor: UIColor.black])
            }
        }
        try UIGraphicsPDFRenderer(bounds: bounds).writePDF(to: file) { context in
            context.beginPage()
            image.draw(in: bounds)
        }
        let scan = try PDFScanner.scan(url: file, title: "Raster sample", forceOCR: false) { _, _ in }
        let page = try XCTUnwrap(scan.pages.first)
        XCTAssertTrue(page.usedOCR, scan.warnings.joined(separator: " "))
        XCTAssertTrue(page.text.contains("48"), page.text)
        let guide = PatternPlan.make(pages: scan.pages, charts: [])
        XCTAssertEqual(guide.steps.compactMap { $0.castOn?.target }, [48], page.text)
        XCTAssertTrue(guide.steps.contains { PatternPlan.rowText($0.instruction, row: 2)?.lowercased().contains("purl") == true }, page.text)
    }
}
#endif

extension PatternSafetyTests {
    func testReaderCanMarkSeparateCountsOnlyForCastOn() {
        let scan = "Using grey, cast on 34 36 42 50 52 sts."
        XCTAssertNil(PatternPlan.castCount(scan))
        let fixed = ReadingAudit.separatedCounts(scan)
        XCTAssertEqual(fixed, "Using grey, cast on 34, 36, 42, 50, 52 sts.")
        XCTAssertEqual(PatternSizing(order: "A B C D E", selection: "D").render(fixed ?? ""), "Using grey, cast on 50 sts.")
        XCTAssertNil(ReadingAudit.separatedCounts("Knit 2 3 4 sts."))
        XCTAssertNil(ReadingAudit.separatedCounts("CO 34, 36, 42, 50, 52 sts."))
    }

    func testOtherNumbersDoNotCreateFalseCastConflicts() throws {
        let first = LocatedText(text: "Row 1: P2, cast on 4 sts.", bounds: ChartCrop())
        let retry = LocatedText(text: "Row 7: P2, cast on 4 sts.", bounds: ChartCrop())
        let c = try XCTUnwrap(ReadingAudit.checks(page: 1, lines: [first], retry: [retry]).first)
        XCTAssertFalse(c.needsDecision)
        XCTAssertEqual(c.reason, "The scans disagree on a number")
    }

    func testManySizesAcrossFormats() throws {
        // Generated series exercise the first, last and every interior position.
        for count in 3...12 {
            let labels = (1...count).map(String.init)
            let values = (0..<count).map { String(32 + 4*$0) }
            let options = [
                values.joined(separator: ", "),
                values[0] + " (" + values.dropFirst().joined(separator: ", ") + ")",
                values[0] + " {" + values.dropFirst().joined(separator: " ") + "}",
                values.enumerated().map { $0.offset.isMultiple(of: 2) ? $0.element : "(" + $0.element + ")" }.joined(separator: " ")
            ]
            for list in options {
                var step = GuideStep(title: "Cast on", instruction: "CO " + list + " sts.", pageNumber: 1)
                step.castOn = CastOn(target: PatternPlan.castCount(step.instruction))
                XCTAssertNil(step.castOn?.target)
                for (index, label) in labels.enumerated() {
                    let size = PatternSizing(order: labels.joined(separator: " "), selection: label)
                    XCTAssertEqual(size.castTarget(step), Int(values[index]), "Size \(label), source \(list)")
                }
            }
        }
    }
}

extension PatternSafetyTests {
    func testPaleRulingRetainsOriginalPixelsAndGeometry() throws {
        var image = ChartRaster(width: 240, height: 160, rgba: [UInt8](repeating: 255, count: 240*160*4))
        for y in 20...140 {
            for x in 20...220 where (x-20) % 20 == 0 || (y-20) % 20 == 0 {
                let offset = (y*image.width+x)*4
                for channel in 0..<3 { image.rgba[offset+channel] = 244 }
            }
        }
        let mask = try XCTUnwrap(ReadingAudit.paleGridMask(image))
        XCTAssertEqual(image.rgba[(20*image.width+20)*4], 244)
        let grids = ReadingAudit.extraGrids(GridFinder.find(mask), beside: [])
        XCTAssertEqual(grids.count, 1)
        XCTAssertEqual(grids.first?.rows, 6)
        XCTAssertEqual(grids.first?.columns, 10)
        XCTAssertTrue(ReadingAudit.needsGridRetry(text: "Use either the written instructions below or the chart, choosing your preferred method.", current: []))
    }
}
