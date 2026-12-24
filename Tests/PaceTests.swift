import XCTest
#if SWIFT_PACKAGE
@testable import PurlBloomCore
#else
@testable import PurlBloom
#endif

final class PaceTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_790_000_000)
    private func at(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }

    /// A project whose first counter has a goal, with taps and sessions given in minutes.
    private func workspace(
        taps: [Double], sessions: [(Double, Double)], goal: Int? = 100, value: Int? = nil
    ) -> AppData {
        var project = KnittingProject(name: "Cardigan")
        project.counters[0].goal = goal
        project.counters[0].value = value ?? taps.count
        let id = project.id, source = project.counters[0].id
        return AppData(
            projects: [project],
            sessions: sessions.map { KnittingSession(projectID: id, start: at($0.0), end: at($0.1)) },
            rowEvents: taps.map { RowEvent(projectID: id, sourceID: source, date: at($0), delta: 1) })
    }
    private func pace(_ data: AppData, now: Double = 100_000) -> KnittingPace? {
        data.pace(projectID: data.projects[0].id, sourceID: data.projects[0].counters[0].id, now: at(now))
    }
    private func left(_ data: AppData, now: Double = 100_000) -> KnittingTimeLeft? {
        data.timeLeft(projectID: data.projects[0].id, counterID: data.projects[0].counters[0].id, now: at(now))
    }
    private func every(_ gap: Double, _ count: Int, from: Double = 0) -> [Double] {
        (0..<count).map { from + Double($0) * gap }
    }

    func testSteadyRowsGivePaceAndRoundedTimeLeft() throws {
        let data = workspace(taps: every(2, 21), sessions: [(0, 40)], goal: 60)
        XCTAssertEqual(try XCTUnwrap(pace(data)).secondsPerRow, 120, accuracy: 0.001)
        XCTAssertEqual(pace(data)?.label, "About 30 rows an hour")
        XCTAssertEqual(left(data)?.text, "About 1h 20m left")
        XCTAssertEqual(left(data)?.spoken, "About 1 hour 20 minutes left")
    }

    func testNoGoalReachedGoalAndFinishedProjectShowNothing() {
        let taps = every(2, 21)
        XCTAssertNil(left(workspace(taps: taps, sessions: [(0, 40)], goal: nil)))
        XCTAssertNil(left(workspace(taps: taps, sessions: [(0, 40)], goal: 21)))
        XCTAssertNil(left(workspace(taps: taps, sessions: [(0, 40)], goal: 20)))
        var data = workspace(taps: taps, sessions: [(0, 40)])
        XCTAssertNotNil(left(data))
        data.projects[0].review = ProjectReview(completedAt: at(50))
        XCTAssertNil(left(data))
        XCTAssertNil(data.timeLeft(projectID: UUID(), counterID: UUID()))
        XCTAssertNil(data.timeLeft(projectID: data.projects[0].id, counterID: UUID()))
        XCTAssertNil(AppData().recentPace(projectID: UUID()))
    }

    func testNeedsEightTimedRowsAndTenMinutes() {
        XCTAssertNil(pace(workspace(taps: [], sessions: [(0, 40)])))
        XCTAssertNil(pace(workspace(taps: every(2, 8), sessions: [(0, 40)])))
        XCTAssertNotNil(pace(workspace(taps: every(2, 9), sessions: [(0, 40)])))
        // Half-minute rows need ten minutes of them.
        XCTAssertNil(pace(workspace(taps: every(0.5, 20), sessions: [(0, 40)])))
        XCTAssertNotNil(pace(workspace(taps: every(0.5, 21), sessions: [(0, 40)])))
    }

    func testRowsWithClockOffDoNotChangePace() throws {
        XCTAssertNil(pace(workspace(taps: every(2, 40), sessions: [])))
        // Quick rows counted between two sessions, then a catch-up as the clock starts.
        let taps = every(3, 11) + every(0.5, 30, from: 40) + [100, 100.02, 100.04, 100.06] + every(3, 11, from: 103)
        let data = workspace(taps: taps, sessions: [(0, 31), (99.9, 140)])
        XCTAssertEqual(try XCTUnwrap(pace(data)).secondsPerRow, 180, accuracy: 1)
    }

    func testRowSplitByPauseCountsOnlyClockTime() throws {
        // The tap at 20 finishes at clock minute 20 after an hour away.
        let taps = every(4, 5) + every(4, 6, from: 80)
        let data = workspace(taps: taps, sessions: [(0, 18), (78, 110)])
        XCTAssertEqual(try XCTUnwrap(pace(data)).secondsPerRow, 240, accuracy: 0.001)
    }

    func testClockLeftOnOvernightDoesNotSlowPace() throws {
        let taps = every(2, 10) + every(2, 6, from: 600)
        let data = workspace(taps: taps, sessions: [(0, 620)])
        XCTAssertEqual(try XCTUnwrap(pace(data)).secondsPerRow, 120, accuracy: 0.001)
    }

    func testRunningClockIsIncluded() throws {
        var data = workspace(taps: every(2, 12), sessions: [])
        XCTAssertNil(pace(data, now: 23))
        data.projects[0].clock.startedAt = at(-60)
        data.projects[0].statisticsSessionStart = at(0)
        XCTAssertEqual(try XCTUnwrap(pace(data, now: 23)).secondsPerRow, 120, accuracy: 0.001)
        // Hours without another tap change nothing.
        XCTAssertEqual(pace(data, now: 600), pace(data, now: 23))
        // Rows dated after now are ignored.
        XCTAssertNil(pace(data, now: 10))
    }

    func testUndoneRowsCancelOut() throws {
        let clean = workspace(taps: every(2, 15), sessions: [(0, 60)])
        var data = clean
        let project = data.projects[0].id, source = data.projects[0].counters[0].id
        // Mistaken taps, undone through the real path.
        for minute in [28.5, 28.6, 28.7] { data.logRows(projectID: project, sourceID: source, delta: 1, at: at(minute)) }
        for _ in 0..<3 { data.logRows(projectID: project, sourceID: source, delta: -1, at: at(29)) }
        XCTAssertEqual(pace(data), pace(clean))
        // Stored minus events cancel the rows before them too.
        for minute in [28.5, 28.7] {
            data.rowEvents?.append(RowEvent(projectID: project, sourceID: source, date: at(minute), delta: 1))
        }
        for _ in 0..<2 {
            data.rowEvents?.append(RowEvent(projectID: project, sourceID: source, date: at(29), delta: -1))
        }
        XCTAssertEqual(pace(data), pace(clean))
        // Undoing rows from before records began uses up the next rows.
        var early = clean
        for _ in 0..<7 {
            early.rowEvents?.insert(RowEvent(projectID: project, sourceID: source, date: at(-1), delta: -1), at: 0)
        }
        XCTAssertNil(pace(early))
        for _ in 0..<20 {
            early.rowEvents?.insert(RowEvent(projectID: project, sourceID: source, date: at(-1), delta: -1), at: 0)
        }
        XCTAssertNil(pace(early))
    }

    func testRecentRowsReplaceOldPace() throws {
        let data = workspace(taps: every(10, 60) + every(2, 40, from: 602), sessions: [(0, 700)])
        XCTAssertEqual(try XCTUnwrap(pace(data)).secondsPerRow, 120, accuracy: 0.001)
    }

    func testPairedTapsAndMixedRowsUseTheAverage() throws {
        // Two rows are tapped together every six minutes.
        let pairs = every(6, 12).flatMap { [$0, $0 + 0.05] }
        XCTAssertEqual(
            try XCTUnwrap(pace(workspace(taps: pairs, sessions: [(0, 100)]))).secondsPerRow, 180, accuracy: 2)
        // One-minute plain rows alternate with three-minute lace rows.
        let lace = every(4, 11).flatMap { [$0, $0 + 1] }
        XCTAssertEqual(
            try XCTUnwrap(pace(workspace(taps: lace, sessions: [(0, 100)]))).secondsPerRow, 120, accuracy: 4)
    }

    func testVeryUnevenRowsShowNothing() {
        var minute = 0.0
        let taps = (0..<30).map { i -> Double in
            minute += i % 5 < 2 ? 30 : 1
            return minute
        }
        XCTAssertNil(pace(workspace(taps: taps, sessions: [(0, 1000)])))
    }

    func testOtherCountersAndProjectsStaySeparate() {
        var data = workspace(taps: every(2, 15), sessions: [(0, 60)])
        let before = pace(data)
        let project = data.projects[0].id, other = data.projects[0].counters[1].id
        for minute in every(0.7, 40) {
            data.rowEvents?.append(RowEvent(projectID: project, sourceID: other, date: at(minute), delta: 1))
            data.rowEvents?.append(
                RowEvent(projectID: UUID(), sourceID: data.projects[0].counters[0].id, date: at(minute), delta: 1))
        }
        data.sessions?.append(KnittingSession(projectID: UUID(), start: at(-10), end: at(900)))
        XCTAssertEqual(pace(data), before)
        // Statistics follow the counter used last.
        XCTAssertEqual(
            data.recentPace(projectID: project, now: at(100)),
            data.pace(projectID: project, sourceID: other, now: at(100)))
        XCTAssertNotNil(data.recentPace(projectID: project, now: at(100)))
    }

    func testOverlappingAndUnsortedSessionsAreNotCountedTwice() throws {
        let data = workspace(taps: every(2, 20), sessions: [(20, 40), (0, 25), (5, 10), (3, 3)])
        XCTAssertEqual(try XCTUnwrap(pace(data)).secondsPerRow, 120, accuracy: 0.001)
    }

    func testMidnightAndClockChangeUseRealElapsedTime() throws {
        // Adelaide skips 2am to 3am on 4 October 2026, at 16:30Z the day before.
        let evening = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-10-03T14:00:00Z"))
        let offset = evening.timeIntervalSince(start) / 60
        let data = workspace(taps: every(10, 24, from: offset), sessions: [(offset, offset + 240)])
        XCTAssertEqual(try XCTUnwrap(pace(data)).secondsPerRow, 600, accuracy: 0.001)
    }

    func testGuideSectionUsesLinkedCounterOrItsOwnRows() throws {
        var project = KnittingProject(name: "Sweater")
        let step = GuideStep(title: "Yoke", instruction: "Knit", pageNumber: 1, rowGoal: 40)
        project.pattern = PatternGuide(filename: "k.pdf", displayName: "K", pages: [], steps: [step], warnings: [])
        for linked in [true, false] {
            var data = AppData(projects: [project])
            data.projects[0].linkRowsToGuide = linked
            data.projects[0].clock.startedAt = start
            data.projects[0].statisticsSessionStart = start
            for i in 1...10 { try data.workRow(projectID: project.id, stepID: step.id, delta: 1, at: at(Double(i) * 3)) }
            XCTAssertEqual(data.sectionTimeLeft(projectID: project.id, now: at(31))?.text, "About 1h 30m left")
            XCTAssertNotNil(data.recentPace(projectID: project.id, now: at(31)))
            data.projects[0].pattern?.steps[0].rowGoal = nil
            XCTAssertNil(data.sectionTimeLeft(projectID: project.id, now: at(31)))
            data.projects[0].pattern?.steps[0].rowGoal = 10
            XCTAssertNil(data.sectionTimeLeft(projectID: project.id, now: at(31)))
        }
    }

    func testRoundingAndLabels() {
        func text(_ minutes: Double) -> String { KnittingTimeLeft(seconds: minutes * 60).text }
        XCTAssertEqual(text(0.2), "Less than 5m left")
        XCTAssertEqual(text(5), "About 5m left")
        XCTAssertEqual(text(43), "About 45m left")
        XCTAssertEqual(text(59), "About 1h left")
        XCTAssertEqual(text(77), "About 1h 20m left")
        XCTAssertEqual(text(299), "About 5h left")
        XCTAssertEqual(text(12.4 * 60), "About 12h left")
        XCTAssertEqual(text(234 * 60), "About 230h left")
        XCTAssertEqual(text(1000 * 60), "About 1000h left")
        XCTAssertEqual(text(999_999 * 600), "More than 1000h left")
        XCTAssertEqual(KnittingTimeLeft(seconds: 3600).spoken, "About 1 hour left")
        XCTAssertEqual(KnittingTimeLeft(seconds: 60).spoken, "Less than 5 minutes left")
        func label(_ gap: Double) -> String? {
            pace(workspace(taps: every(gap, 12), sessions: [(0, 10_000)]))?.label
        }
        XCTAssertEqual(label(17), "About 3.5 rows an hour")
        XCTAssertEqual(label(60), "About 1 row an hour")
        XCTAssertEqual(label(200), "Less than 1 row an hour")
    }

    func testLargeHistoryIsQuick() {
        // 40,000 rows over 2,000 sessions, and the worst case of a counter with none.
        let taps = every(2, 40_000)
        let data = workspace(taps: taps, sessions: (0..<2_000).map { (Double($0) * 40, Double($0) * 40 + 39.5) })
        let id = data.projects[0].id
        for (name, source) in [("in use", data.projects[0].counters[0].id), ("unused", UUID())] {
            let began = Date()
            var found: KnittingPace?
            for _ in 0..<20 { found = data.pace(projectID: id, sourceID: source, now: at(100_000)) }
            let each = Date().timeIntervalSince(began) / 20
            print("Pace over 40,000 rows, counter \(name): \(each * 1000) ms")
            XCTAssertEqual(found != nil, name == "in use")
            XCTAssertLessThan(each, 0.25)
        }
    }
}
