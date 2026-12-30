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
