import XCTest
#if SWIFT_PACKAGE
@testable import PurlBloomCore
#else
@testable import PurlBloom
#endif

final class PurlBloomTests: XCTestCase {
    func testTimerSurvivesPersistenceAndExcludesPausedTime() throws {
        let start = Date(timeIntervalSince1970: 1000)
        var clock = KnittingClock()
        clock.resume(at: start)
        let bytes = try JSONEncoder().encode(clock)
        var reloaded = try JSONDecoder().decode(KnittingClock.self, from: bytes)
        XCTAssertEqual(reloaded.elapsed(at: start.addingTimeInterval(120)), 120)
        reloaded.pause(at: start.addingTimeInterval(120))
        XCTAssertEqual(reloaded.elapsed(at: start.addingTimeInterval(600)), 120)
        reloaded.resume(at: start.addingTimeInterval(600))
        XCTAssertEqual(reloaded.elapsed(at: start.addingTimeInterval(630)), 150)
    }

    func testRepeatedStartAndPauseDoNotDoubleCount() {
        let t = Date(timeIntervalSince1970: 1000)
        var clock = KnittingClock()
        clock.resume(at: t)
        clock.resume(at: t.addingTimeInterval(10))
        clock.pause(at: t.addingTimeInterval(60))
        clock.pause(at: t.addingTimeInterval(120))
        XCTAssertEqual(clock.accumulated, 60)
    }

    func testClockChangeDoesNotProduceNegativeTime() {
        var clock = KnittingClock()
        clock.resume(at: Date(timeIntervalSince1970: 1000))
        XCTAssertEqual(clock.elapsed(at: Date(timeIntervalSince1970: 900)), 0)
    }

    func testCounterBoundsAndIndependence() {
        var a = RowCounter(name: "Rows")
        let b = RowCounter(name: "Sleeve")
        a.increment(by: -1)
        XCTAssertEqual(a.value, 0)
        a.increment(by: 1)
        XCTAssertEqual(a.value, 1)
        XCTAssertEqual(b.value, 0)
        a.value = 999_999
        a.increment(by: 1)
        XCTAssertEqual(a.value, 999_999)
    }

    func testCounterSelectionHandlesDeletionAndEmptyList() {
        var project = KnittingProject(name: "Test")
        project.selectedCounterID = project.counters[0].id
        project.selectNextCounter()
        XCTAssertEqual(project.selectedCounter?.id, project.counters[1].id)
        project.counters.removeLast()
        XCTAssertEqual(project.selectedCounter?.id, project.counters[0].id)
        project.counters = []
        project.selectNextCounter()
        XCTAssertNil(project.selectedCounter)
    }

    func testGuidePreservesSizesRepeatsAndPageReferences() {
        let page = PatternPage(number: 3, text: "BODY\nCast on 40 (44, 48) stitches.\nRow 1: Knit.\nRow 2: Purl.\nRepeat rows 1–2 six times.\nAt the same time, follow chart A.", usedOCR: true)
        let result = GuideBuilder.build(pages: [page])
        XCTAssertTrue(result.steps.allSatisfy { $0.pageNumber == 3 })
        XCTAssertTrue(result.steps.contains { $0.instruction.contains("40 (44, 48)") })
        XCTAssertTrue(result.steps.contains { $0.instruction.contains("Repeat rows 1–2 six times.") })
        XCTAssertEqual(result.steps.filter { $0.instruction.contains("Row 1:") }.count, 1)
        XCTAssertTrue(result.warnings.contains { $0.contains("OCR") })
        XCTAssertTrue(result.warnings.contains { $0.contains("Page 3") })
    }

    func testBlankChartPageIsReportedAndNoInstructionsInvented() {
        let result = GuideBuilder.build(pages: [PatternPage(number: 2, text: "  \n", usedOCR: true)])
        XCTAssertTrue(result.steps.isEmpty)
        XCTAssertTrue(result.warnings.contains { $0.contains("Page 2") })
    }

    func testLongTextIsNotTruncated() {
        let text = (1...80).map { "Line \($0) says something about knitting." }.joined(separator: "\n")
        let result = GuideBuilder.build(pages: [PatternPage(number: 1, text: text, usedOCR: false)])
        XCTAssertEqual(result.reference, text)
    }

    func testBackupValidationRejectsTraversalAndFutureSchemas() throws {
        var project = KnittingProject(name: "Test")
        project.pattern = PatternGuide(filename: "../outside.pdf", displayName: "Bad", pages: [], steps: [], warnings: [])
        XCTAssertThrowsError(try AppData(projects: [project]).validate())
        XCTAssertThrowsError(try AppData(schemaVersion: 99).validate())
        XCTAssertNoThrow(try AppData(projects: [KnittingProject(name: "Valid")]).validate())
    }

    func testBackupRoundTripPreservesGuideCompletionAndPDFBytes() throws {
        let pdf = Data("%PDF-fixture".utf8)
        var project = KnittingProject(name: "Cardigan")
        var step = GuideStep(title: "Cast on", instruction: "Cast on 40 stitches.", pageNumber: 1)
        step.isComplete = true
        project.pattern = PatternGuide(filename: "sample.pdf", displayName: "Sample", pages: [], steps: [step], warnings: [])
        let backup = PurlBackup(data: AppData(projects: [project]), pdfs: ["sample.pdf": pdf])
        let decoded = try JSONDecoder().decode(PurlBackup.self, from: JSONEncoder().encode(backup))
        XCTAssertEqual(decoded.data, backup.data)
        XCTAssertEqual(decoded.pdfs["sample.pdf"], pdf)
        XCTAssertTrue(decoded.data.projects[0].pattern!.steps[0].isComplete)
    }
}
