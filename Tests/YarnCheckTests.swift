import XCTest
#if SWIFT_PACKAGE
@testable import PurlBloomCore
#else
@testable import PurlBloom
#endif

final class YarnCheckTests: XCTestCase {
    private let english = Locale(identifier: "en_AU")

    /// Weighings are given as grams and rows on the first counter.
    private func project(_ weighings: [(Double, Int)], now: Int? = nil, goal: Int? = 100) -> KnittingProject {
        var project = KnittingProject(name: "Cardigan")
        project.counters[0].goal = goal
        project.counters[0].value = now ?? weighings.last?.1 ?? 0
        let id = project.counters[0].id
        project.weighings = weighings.map { YarnWeighing(grams: $0.0, counterID: id, rows: $0.1) }
        return project
    }
    private func estimate(_ project: KnittingProject) -> YarnEstimate? {
        if case .estimate(let estimate) = project.yarnAnswer { return estimate }
        return nil
    }
    private func guideProject(targets: [Int?], done: Int = 0) -> KnittingProject {
        var project = project([(100, 0), (80, 20)], now: 20, goal: nil)
        var steps = targets.enumerated().map {
            GuideStep(title: "Part \($0.offset)", instruction: "", pageNumber: 1, rowGoal: $0.element)
        }
        steps[0].rowsWorked = done
        project.pattern = PatternGuide(filename: "a.pdf", displayName: "A", pages: [], steps: steps, warnings: [])
        return project
    }

    func testEnoughCloseAndShort() throws {
        // 1 g a row over 40 g, so 17.5% is kept to spare.
        let enough = try XCTUnwrap(estimate(project([(92, 22), (52, 62)])))
        XCTAssertEqual(enough.rate.perRow, 1, accuracy: 1e-9)
        XCTAssertEqual(enough.rate.margin, 0.175, accuracy: 1e-9)
        XCTAssertEqual(enough.verdict, .enough)
        XCTAssertEqual(
            enough.message(locale: english), "You’ll use about 38 g more to reach your goal and have about 52 g left.")
        XCTAssertEqual(enough.headline, "Looks like enough")
        XCTAssertTrue(enough.spareText(locale: english).contains("at least 7 g to spare"))

        let short = try XCTUnwrap(estimate(project([(80, 20), (40, 48)], goal: 88)))
        XCTAssertEqual(short.verdict, .short)
        XCTAssertEqual(
            short.message(locale: english),
            "You’ll use about 58 g more to reach your goal and have about 40 g left. You may run about 18 g short.")

        XCTAssertEqual(estimate(project([(82, 22), (42, 62)]))?.verdict, .close)
        XCTAssertEqual(estimate(project([(78, 22), (38, 62)]))?.verdict, .close)
        XCTAssertEqual(estimate(project([(77, 22), (37, 62)]))?.verdict, .short)
        XCTAssertEqual(estimate(project([(84.7, 22), (44.7, 62)]))?.verdict, .enough)
        XCTAssertEqual(estimate(project([(84.6, 22), (44.6, 62)]))?.verdict, .close)
    }

    func testShortfallNeverReadsAsZero() throws {
        for tenth in 0...30 {
            let grams = 38 - Double(tenth) / 10
            let result = try XCTUnwrap(estimate(project([(grams + 40, 22), (grams, 62)])))
            XCTAssertFalse(result.message(locale: english).contains("about 0 g short"), "\(grams)")
        }
        // No yarn left at all is still an answer.
        let empty = try XCTUnwrap(estimate(project([(20, 0), (0, 20)])))
        XCTAssertEqual(empty.verdict, .short)
        XCTAssertTrue(empty.message(locale: english).contains("have about 0 g left"))
    }

    func testSaysWhatIsMissing() {
        XCTAssertEqual(project([]).yarnAnswer, .noWeighings)
        XCTAssertEqual(KnittingProject(name: "Plain").yarnAnswer, .noWeighings)
        XCTAssertEqual(project([(100, 0)]).yarnAnswer, .oneWeighing)
        XCTAssertEqual(project([(100, 10), (90, 10)]).yarnAnswer, .noNewRows)
        XCTAssertEqual(project([(100, 10), (100, 20)]).yarnAnswer, .tooSmall)
        XCTAssertEqual(project([(100, 10), (97.5, 20)]).yarnAnswer, .tooSmall)
        XCTAssertEqual(project([(100, 10), (80, 11)]).yarnAnswer, .tooSmall)
        XCTAssertNotNil(estimate(project([(100, 10), (97, 12)])))
        XCTAssertEqual(project([(100, 10), (80, 100)]).yarnAnswer, .nothingLeftToKnit)
        XCTAssertEqual(project([(100, 10), (80, 20)], now: 110).yarnAnswer, .nothingLeftToKnit)
        XCTAssertEqual(project([(100, 10), (80, 20)], now: 60).yarnAnswer, .weighAgain)
        var finished = project([(100, 10), (80, 20)])
        finished.setFinished(true)
        XCTAssertEqual(finished.yarnAnswer, .finished)
        var deleted = project([(100, 10), (80, 20)])
        deleted.counters.removeFirst()
        XCTAssertEqual(deleted.yarnAnswer, .counterDeleted)
        XCTAssertNil(deleted.yarnAnswer.rateText())
        for answer in [project([]).yarnAnswer, deleted.yarnAnswer, finished.yarnAnswer] {
            XCTAssertFalse(answer.headline.isEmpty)
            XCTAssertFalse(answer.message().isEmpty)
        }
    }

    func testNoGoalStillGivesUseAndRowsCovered() {
        let answer = project([(100, 0), (60, 40)], goal: nil).yarnAnswer
        guard case .noGoal(let rate, let rows, true) = answer else { return XCTFail("\(answer)") }
        XCTAssertEqual(rate.perRow, 1, accuracy: 1e-9)
        XCTAssertEqual(rows, 51)
        XCTAssertEqual(answer.rateText(locale: english), "About 1 g a row")
        XCTAssertTrue(answer.message(locale: english).hasSuffix("enough for about 51 more rows."))
        let one = project([(43, 0), (3, 40)], now: 41, goal: nil).yarnAnswer
        XCTAssertTrue(one.message(locale: english).hasSuffix("about 1 more row."))
        let none = project([(40.5, 0), (0.5, 40)], goal: nil).yarnAnswer
        XCTAssertTrue(none.message(locale: english).hasSuffix("less than one more row."))
    }

    func testRowsSinceTheLastWeighingAreAllowedFor() throws {
        let result = try XCTUnwrap(estimate(project([(100, 0), (60, 40)], now: 50)))
        XCTAssertEqual(result.have, 50, accuracy: 1e-9)
        XCTAssertEqual(result.need, 50, accuracy: 1e-9)
        XCTAssertEqual(result.spare, 60 * 0.175, accuracy: 1e-9)
        XCTAssertEqual(result.verdict, .close)
    }

    func testAveragesTheLastThreeStretchesAndLooksFurtherWhenTheyAreSmall() throws {
        // The first stretch is far heavier and is left out.
        let recent = try XCTUnwrap(estimate(project([(200, 0), (100, 10), (90, 20), (80, 30), (70, 40)])))
        XCTAssertEqual(recent.rate.perRow, 1, accuracy: 1e-9)
        let small = try XCTUnwrap(estimate(project([(50, 0), (49, 2), (48, 4), (47, 6), (46, 8), (45, 10)])))
        XCTAssertEqual(small.rate.perRow, 0.5, accuracy: 1e-9)
        // Little yarn weighed off means a wider margin.
        XCTAssertEqual(small.rate.margin, 0.15 + 1 / 3.0, accuracy: 1e-9)
    }

    func testAddedYarn() throws {
        // A heavier pile keeps the earlier rate and starts from the new weight.
        let heavier = try XCTUnwrap(estimate(project([(60, 0), (20, 40), (120, 41)])))
        XCTAssertEqual(heavier.rate.perRow, 1, accuracy: 1e-9)
        XCTAssertEqual(heavier.have, 120)
        XCTAssertEqual(project([(20, 40), (120, 41)]).yarnAnswer, .startedAgain)
        // Marked by hand when the total still went down.
        var marked = project([(60, 0), (50, 40)])
        XCTAssertNotNil(estimate(marked))
        marked.weighings?[1].addedYarn = true
        XCTAssertEqual(marked.yarnAnswer, .startedAgain)
        marked.weighings?.append(YarnWeighing(grams: 40, counterID: marked.counters[0].id, rows: 50))
        marked.counters[0].value = 50
        XCTAssertEqual(try XCTUnwrap(estimate(marked)).rate.perRow, 1, accuracy: 1e-9)
    }

    func testUndoneRows() {
        var undone = project([(100, 0), (60, 40)], now: 39)
        XCTAssertEqual(undone.yarnAnswer, .countWentBack)
        undone.counters[0].value = 40
        XCTAssertNotNil(estimate(undone))
        // Weighed again after ripping back: the wool wound back on is not counted as negative use.
        let ripped = project([(100, 0), (60, 40), (70, 30), (50, 50)])
        XCTAssertEqual(estimate(ripped)?.rate.perRow ?? 0, 1, accuracy: 1e-9)
        XCTAssertEqual(project([(60, 40), (55, 30)]).yarnAnswer, .startedAgain)
    }

    func testSettingTheCounterBackNeedsAFreshWeighing() throws {
        let before = AppData(projects: [project([(100, 0), (60, 40)], now: 45)])
        var after = before
        after.projects[0].counters[0].value = 0
        after.noteCountResets(previous: before)
        XCTAssertEqual(after.projects[0].weighings?.map(\.countReset), [nil, true])
        // Counting past the old number does not bring back a wrong answer.
        after.projects[0].counters[0].value = 60
        XCTAssertEqual(after.projects[0].yarnAnswer, .countWentBack)
        after.projects[0].saveWeighing(
            YarnWeighing(grams: 30, counterID: after.projects[0].counters[0].id, rows: 60))
        let result = try XCTUnwrap(estimate(after.projects[0]))
        XCTAssertEqual(result.rate.perRow, 1, accuracy: 1e-9)
        XCTAssertEqual(result.have, 30)

        // One tap of undo, a small correction above the weighing, and a count set forward are not resets.
        for (from, to) in [(40, 39), (45, 41), (40, 80)] {
            var old = before
            old.projects[0].counters[0].value = from
            var new = old
            new.projects[0].counters[0].value = to
            new.noteCountResets(previous: old)
            XCTAssertNil(new.projects[0].weighings?[1].countReset, "\(from) to \(to)")
        }
        // A first weighing taken before any rows is caught too.
        let cast = AppData(projects: [project([(100, 0)], now: 40)])
        var restarted = cast
        restarted.projects[0].counters[0].value = 0
        restarted.noteCountResets(previous: cast)
        XCTAssertEqual(restarted.projects[0].weighings?[0].countReset, true)
    }

    func testCorrectingAndDeletingWeighings() throws {
        var data = project([(100, 0), (60, 40), (50, 50)])
        var first = try XCTUnwrap(data.weighings?.first)
        first.grams = 90
        data.saveWeighing(first)
        XCTAssertEqual(data.weighings?.map(\.grams), [90, 60, 50])
        // Correcting the count clears a reset. Correcting only the weight does not.
        data.weighings?[2].countReset = true
        var last = try XCTUnwrap(data.weighings?.last)
        last.grams = 51
        data.saveWeighing(last)
        XCTAssertEqual(data.weighings?[2].countReset, true)
        last.rows = 48
        data.saveWeighing(last)
        XCTAssertNil(data.weighings?[2].countReset)
        // Neighbours of a deleted weighing stay apart when yarn was added or the counter reset between them.
        data.weighings?[1].addedYarn = true
        data.weighings?[1].countReset = true
        data.removeWeighing(try XCTUnwrap(data.weighings?[1].id))
        XCTAssertEqual(data.weighings?.count, 2)
        XCTAssertEqual(data.weighings?[0].countReset, true)
        XCTAssertEqual(data.weighings?[1].addedYarn, true)
        data.removeWeighing(UUID())
        XCTAssertEqual(data.weighings?.count, 2)
        for weighing in data.weighings ?? [] { data.removeWeighing(weighing.id) }
        XCTAssertNil(data.weighings)
    }

    func testOtherCountersAreKeptApart() {
        var data = project([(100, 0), (60, 40)])
        let other = data.counters[1].id
        data.counters[1].value = 8
        data.counters[1].goal = 20
        data.weighings?.append(YarnWeighing(grams: 50, counterID: other, rows: 5))
        XCTAssertEqual(data.yarnAnswer, .firstOnCounter)
        // The yarn used while weighing on another counter is not charged to these rows.
        data.weighings?.append(YarnWeighing(grams: 30, counterID: data.counters[0].id, rows: 50))
        data.counters[0].value = 50
        XCTAssertEqual(estimate(data)?.rate.perRow ?? 0, 1, accuracy: 1e-9)
        data.weighings = [
            YarnWeighing(grams: 90, counterID: other, rows: 0), YarnWeighing(grams: 50, counterID: other, rows: 8),
        ]
        XCTAssertEqual(data.yarnAnswer.rateText(locale: english), "About 5 g a count")
        XCTAssertEqual(data.weighingCounter?.id, other)
    }

    func testGuideTargets() throws {
        // The shared Rows counter covers the whole guide when every section has a target.
        var data = guideProject(targets: [30, 40, 20], done: 20)
        var result = try XCTUnwrap(estimate(data))
        XCTAssertEqual(result.finish, .guide)
        XCTAssertEqual(result.need, 70, accuracy: 1e-9)
        XCTAssertTrue(result.message(locale: english).contains("to finish the guide"))
        data.pattern?.steps[1].isComplete = true
        XCTAssertEqual(try XCTUnwrap(estimate(data)).need, 30, accuracy: 1e-9)
        // Otherwise only the current section is known.
        data = guideProject(targets: [30, nil], done: 20)
        result = try XCTUnwrap(estimate(data))
        XCTAssertEqual(result.finish, .section)
        XCTAssertEqual(result.need, 10, accuracy: 1e-9)
        // A goal on the counter comes first.
        data.counters[0].goal = 60
        XCTAssertEqual(estimate(data)?.finish, .goal)
        data.counters[0].goal = nil
        data.linkRowsToGuide = false
        XCTAssertNil(data.rowsLeft(on: data.counters[0].id))
    }

    func testSectionCounterUsesFinishedRowsAndMovesOn() throws {
        var data = guideProject(targets: [30, 40])
        data.counters = [
            RowCounter(name: "Part 0", value: 21, countsTowardStatistics: true), RowCounter(name: "Part 1"),
        ]
        data.weighings = nil
        data.alignGuide(select: true)
        let id = data.counters[0].id
        XCTAssertEqual(data.rowsFinished(on: id), 20)
        XCTAssertEqual(data.weighingCounter?.id, id)
        data.weighings = [
            YarnWeighing(grams: 100, counterID: id, rows: 0), YarnWeighing(grams: 80, counterID: id, rows: 20),
        ]
        var result = try XCTUnwrap(estimate(data))
        XCTAssertEqual(result.finish, .section)
        XCTAssertEqual(result.need, 10, accuracy: 1e-9)
        // Counting through the app keeps the two in step, and the last row still counts.
        var app = AppData(projects: [data])
        for _ in 0..<9 { try app.countFromControl(projectID: data.id, counterID: id, delta: 1) }
        result = try XCTUnwrap(estimate(app.projects[0]))
        XCTAssertEqual(result.need, 1, accuracy: 1e-9)
        try app.countFromControl(projectID: data.id, counterID: id, delta: 1)
        XCTAssertEqual(app.projects[0].yarnAnswer, .nothingLeftToKnit)
        let finished = try XCTUnwrap(app.projects[0].pattern?.steps[0].id)
        app.projects[0].pattern?.finish(finished)
        app.projects[0].alignGuide(select: true)
        XCTAssertEqual(app.projects[0].yarnAnswer, .movedOn(counter: "Part 1"))
        XCTAssertTrue(app.projects[0].countsRows(app.projects[0].counters[1].id))
    }

    func testReadsDecimalPointAndComma() {
        for (text, grams) in [
            ("52", 52.0), ("52.5", 52.5), ("52,5", 52.5), (" 0,25 ", 0.25), (",5", 0.5), ("7.", 7), ("٥٢٫٥", 52.5),
            ("100000", 100_000), ("1.239", 1.24), ("0", 0),
        ] { XCTAssertEqual(YarnWeighing.grams(from: text), grams, text) }
        for text in ["", " ", ".", ",", "-5", "1,2,3", "1.234,5.6", "12,34.5", "1.2.3", "52 g", "100001", "1e3", "nan", "inf", "½"] {
            XCTAssertNil(YarnWeighing.grams(from: text), text)
        }
        for (text, name, amount) in [
            ("1,234", "en_US", 1234.0), ("1,234.5", "en_US", 1234.5), ("1.234", "en_US", 1.234), ("1,234", "de_DE", 1.234),
            ("1.234", "de_DE", 1234), ("1.234,5", "de_DE", 1234.5), ("0,125", "en_US", 0.125), ("12,5", "en_US", 12.5),
            ("1,234,567", "en_US", 1_234_567), ("12", "en_US", 12), ("0", "en_US", 0),
        ] { XCTAssertEqual(YarnWeighing.amount(from: text, locale: Locale(identifier: name)), amount, "\(text) \(name)") }
        // What the editor shows can be read back.
        for name in ["en_AU", "de_DE", "fr_FR"] {
            let text = YarnWeighing.number(1234.25, grouping: false, locale: Locale(identifier: name))
            XCTAssertEqual(YarnWeighing.grams(from: text, locale: Locale(identifier: name)), 1234.25, text)
            let thousandth = YarnWeighing.number(1.234, places: 3, grouping: false, locale: Locale(identifier: name))
            XCTAssertEqual(YarnWeighing.amount(from: thousandth, locale: Locale(identifier: name)), 1.234, thousandth)
        }
        XCTAssertEqual(YarnWeighing.number(52.5, locale: Locale(identifier: "de_DE")), "52,5")
    }

    func testOlderSavesOpenAndWeighingsSurviveABackup() throws {
        let old = AppData(projects: [KnittingProject(name: "Old")])
        let json = try JSONEncoder().encode(old)
        XCTAssertFalse(String(decoding: json, as: UTF8.self).contains("weighings"))
        let opened = try JSONDecoder().decode(AppData.self, from: json)
        try opened.validate()
        XCTAssertNil(opened.projects[0].weighings)

        // The least a weighing can hold still opens.
        let id = UUID()
        let least = #"{"id":"\#(UUID())","date":0,"grams":5,"counterID":"\#(id)","rows":1}"#
        XCTAssertNil(try JSONDecoder().decode(YarnWeighing.self, from: Data(least.utf8)).addedYarn)

        var saved = project([(100, 0), (60.25, 40)])
        saved.weighings?[1].addedYarn = true
        saved.weighings?[0].countReset = true
        let backup = PurlBackup(data: AppData(projects: [saved]), pdfs: [:])
        let restored = try JSONDecoder().decode(PurlBackup.self, from: JSONEncoder().encode(backup))
        try restored.data.validate()
        XCTAssertEqual(restored.data.projects[0].weighings, saved.weighings)
        // A counter deleted since then does not make the backup invalid.
        saved.counters.removeAll()
        XCTAssertNoThrow(try AppData(projects: [saved]).validate())
    }

    func testValidationRejectsImpossibleWeighings() {
        func check(_ change: (inout YarnWeighing) -> Void) -> Bool {
            var data = project([(100, 0), (60, 40)])
            change(&data.weighings![1])
            return (try? AppData(projects: [data]).validate()) != nil
        }
        XCTAssertTrue(check { _ in })
        XCTAssertTrue(check { $0.grams = 0 })
        XCTAssertTrue(check { $0.grams = 100_000 })
        XCTAssertFalse(check { $0.grams = -1 })
        XCTAssertFalse(check { $0.grams = 100_001 })
        XCTAssertFalse(check { $0.grams = .nan })
        XCTAssertFalse(check { $0.grams = .infinity })
        XCTAssertFalse(check { $0.rows = -1 })
        XCTAssertFalse(check { $0.rows = 1_000_000 })
        XCTAssertFalse(check { $0.date = Date(timeIntervalSince1970: .infinity) })
        var data = project([(100, 0)])
        let copy = data.weighings![0]
        data.weighings?.append(copy)
        XCTAssertThrowsError(try AppData(projects: [data]).validate())
        data.weighings = (0..<500).map { YarnWeighing(grams: 1, counterID: UUID(), rows: $0) }
        XCTAssertNoThrow(try AppData(projects: [data]).validate())
        data.weighings?.append(YarnWeighing(grams: 1, counterID: UUID(), rows: 1))
        XCTAssertThrowsError(try AppData(projects: [data]).validate())
    }

    func testExtremeValues() throws {
        let heavy = try XCTUnwrap(estimate(project([(100_000, 0), (0, 2)], goal: 999_999)))
        XCTAssertEqual(heavy.verdict, .short)
        XCTAssertFalse(heavy.message(locale: english).isEmpty)
        let light = project([(100_000, 0), (99_997, 999_998)], goal: 999_999)
        XCTAssertEqual(estimate(light)?.verdict, .enough)
        XCTAssertEqual(light.yarnAnswer.rateText(locale: english), "Less than 0.01 g a row")
        guard case .noGoal(_, 999_999, _) = project([(100_000, 0), (99_997, 999_998)], goal: nil).yarnAnswer
        else { return XCTFail("Rows covered should be limited") }
    }
}
