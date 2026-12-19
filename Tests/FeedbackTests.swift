import XCTest
#if SWIFT_PACKAGE
@testable import PurlBloomCore
#else
@testable import PurlBloom
#endif

final class FeedbackTests: XCTestCase {
    func testFinishAndReopenProject() {
        var project = KnittingProject(name: "Cardigan")
        let now = Date()
        project.clock.resume(at: now.addingTimeInterval(-60))
        project.setFinished(true, at: now)
        XCTAssertFalse(project.clock.isRunning)
        XCTAssertEqual(project.clock.elapsed(), 60)
        XCTAssertEqual(project.review?.completionOnly, true)
        project.review?.completionOnly = nil
        project.review?.notes = "Keep this"
        project.setFinished(true, at: now.addingTimeInterval(10))
        XCTAssertEqual(project.review?.completedAt, now)
        project.setFinished(false)
        XCTAssertNil(project.review?.completedAt)
        XCTAssertEqual(project.review?.notes, "Keep this")
        project.onHold = true
        project.setFinished(true)
        XCTAssertEqual(project.onHold, false)
    }

    func testMetadataDoesNotSwallowUnheadedInstructions() {
        let draft=GuideBuilder.build(pages:[PatternPage(number:1,text:"MATERIALS\nWool yarn.\nCast on 20 stitches.\nRow 1: Knit.\nRow 2: Purl.",usedOCR:false)])
        XCTAssertEqual(draft.steps.count,1)
        XCTAssertEqual(draft.steps[0].title,"Cast on")
        XCTAssertTrue(draft.reference.contains("Wool yarn"))
        XCTAssertTrue(draft.steps[0].instruction.contains("Row 2: Purl."))
    }
    func testCountTriggersPersistentReminderAndStreakTogether() throws {
        var project=KnittingProject(name:"Reminder test")
        project.counters[0].rowNotes=[RowNote(row:1,text:"Start lace")]
        var state=AppData(projects:[project])
        try state.applyCounterChange(projectID:project.id,counterID:project.counters[0].id,delta:1,now:date(21),calendar:calendar)
        let saved=try JSONDecoder().decode(AppData.self,from:JSONEncoder().encode(state))
        XCTAssertEqual(saved.projects[0].counters[0].value,1)
        XCTAssertEqual(saved.pendingReminders?.first?.text,"Start lace")
        XCTAssertEqual(saved.knittingDays,["2026-09-21"])
    }

    func testDecreaseDoesNotTriggerNoteOrAddNewKnittingDay() throws {
        var project=KnittingProject(name:"Undo")
        project.counters[0].value=2
        project.counters[0].rowNotes=[RowNote(row:1,text:"Do not trigger while undoing")]
        var state=AppData(projects:[project])
        try state.applyCounterChange(projectID:project.id,counterID:project.counters[0].id,delta:-1,now:date(21),calendar:calendar)
        XCTAssertTrue((state.pendingReminders ?? []).isEmpty)
        XCTAssertTrue((state.knittingDays ?? []).isEmpty)
    }

    func testDelayedTapCannotMutateRemovedCounter() throws {
        let project=KnittingProject(name:"Deleted counter")
        var state=AppData(projects:[project])
        let removed=state.projects[0].counters.removeFirst()
        let before=state
        XCTAssertThrowsError(try state.applyCounterChange(projectID:project.id,counterID:removed.id,delta:1))
        XCTAssertEqual(state,before)
    }
    func testVersionOneDataLoadsWithoutAnyNewFields() throws {
        let bytes=Data(#"{"schemaVersion":1,"projects":[{"id":"A82ED521-F6C4-49F7-9DDD-B60A6BB08F19","name":"Old cardigan","createdAt":0,"counters":[{"id":"32AEF7A0-E518-4EFD-A9E5-D05804F33EB4","name":"Rows","value":42}],"clock":{"accumulated":1800},"notes":"Keep these notes"}]}"#.utf8)
        var loaded=try JSONDecoder().decode(AppData.self,from:bytes)
        try loaded.validate()
        XCTAssertEqual(loaded.projects[0].counters[0].value,42)
        XCTAssertEqual(loaded.projects[0].clock.accumulated,1800)
        XCTAssertNil(loaded.projects[0].coverFilename)
        XCTAssertNil(loaded.projects[0].charts)
        XCTAssertNil(loaded.knittingDays)
        loaded.schemaVersion=2
        let roundTrip=try JSONDecoder().decode(AppData.self,from:JSONEncoder().encode(loaded))
        XCTAssertEqual(roundTrip.projects[0].notes,"Keep these notes")
    }

    func testOldBackupWithoutMediaLoads() throws {
        let bytes=Data(#"{"format":"PurlBloom-1","data":{"schemaVersion":1,"projects":[]},"pdfs":{}}"#.utf8)
        let loaded=try JSONDecoder().decode(PurlBackup.self,from:bytes)
        XCTAssertNil(loaded.media)
        XCTAssertEqual(loaded.format,"PurlBloom-1")
        XCTAssertNoThrow(try loaded.data.validate())
    }

    func testNewFeaturesSurviveRoundTrip() throws {
        var project=KnittingProject(name:"New scarf")
        project.icon = .scarf;project.coverFilename="cover.jpg"
        project.counters[0].rowNotes=[RowNote(row:20,text:"Change yarn",repeatEvery:20)]
        project.charts=[KnittingChart(name:"Lace repeat",rows:20,columns:8)]
        project.review=ProjectReview(rating:5,difficulty:4,makeAgain:.yes,notes:"Use softer yarn",completedAt:Date(timeIntervalSince1970:0))
        let original=AppData(projects:[project],knittingDays:["2026-09-20"])
        try original.validate()
        let loaded=try JSONDecoder().decode(AppData.self,from:JSONEncoder().encode(original))
        XCTAssertEqual(original,loaded)
    }

    func testHeadingsAreNotStandaloneSteps() {
        let draft=GuideBuilder.build(pages:[PatternPage(number:1,text:"MY CARDIGAN\nMATERIALS\nSoft yarn\nBODY\nCast on 40 stitches.\n\nRow 1: Knit.\nRow 2: Purl.\nRepeat these rows 10 times.\nSLEEVES\nPick up 20 stitches.",usedOCR:false)])
        XCTAssertEqual(draft.steps.count,2)
        XCTAssertEqual(draft.steps[0].title,"Body")
        XCTAssertTrue(draft.steps[0].instruction.contains("Repeat these rows 10 times."))
        XCTAssertFalse(draft.steps.contains{$0.instruction == "BODY"})
        XCTAssertTrue(draft.reference.contains("Soft yarn"))
        XCTAssertTrue(draft.steps.allSatisfy{$0.title.count<=64})
    }

    func testInstructionsContinueAcrossPagesAndWrappedLines() {
        let draft=GuideBuilder.build(pages:[
            PatternPage(number:1,text:"BODY\nCast on 40 (44, 48) stitches.\nWork in stocking stitch until the piece",usedOCR:false),
            PatternPage(number:2,text:"measures 20 cm.\nAt the same time, increase every fourth row.\nFINISHING\nBind off loosely.",usedOCR:false)
        ])
        XCTAssertEqual(draft.steps.count,2)
        XCTAssertEqual(draft.steps[0].sourcePages,[1,2])
        XCTAssertTrue(draft.steps[0].instruction.contains("piece measures 20 cm."))
        XCTAssertTrue(draft.steps[0].instruction.contains("40 (44, 48)"))
        XCTAssertTrue(draft.steps[0].instruction.contains("At the same time"))
    }

    func testNoHeadingOnlyTasksAreInvented() {
        let draft=GuideBuilder.build(pages:[PatternPage(number:1,text:"A LOVELY SWEATER\nMATERIALS\nYarn and needles.\nSLEEVES",usedOCR:false)])
        XCTAssertTrue(draft.steps.isEmpty)
        XCTAssertTrue(draft.reference.contains("Yarn and needles"))
    }

    func testTwentyRowChartRepeatsCorrectly() {
        var chart=KnittingChart(name:"20 row lace",rows:20,columns:4)
        chart.currentRow=20
        chart.advanceRow()
        XCTAssertEqual(chart.currentRow,1)
        XCTAssertEqual(chart.repeatNumber,2)
        XCTAssertEqual(chart.currentStitch,0)
        chart.previousRow()
        XCTAssertEqual(chart.currentRow,20)
        XCTAssertEqual(chart.repeatNumber,1)
    }

    func testFlatAndRoundDirections() {
        var chart=KnittingChart(name:"Directions",rows:20,columns:3)
        XCTAssertTrue(chart.rightToLeft)
        XCTAssertEqual(chart.activeColumns,[2,1,0])
        chart.currentRow=2
        XCTAssertFalse(chart.rightToLeft)
        XCTAssertEqual(chart.activeColumns,[0,1,2])
        XCTAssertFalse(chart.rightSide)
        chart.direction = .round
        XCTAssertTrue(chart.rightToLeft)
        XCTAssertTrue(chart.rightSide)
    }

    func testOddLengthFlatRepeatsStillAlternateDirection() {
        var chart=KnittingChart(name:"Odd repeat",rows:3,columns:3)
        chart.currentRow=3;chart.advanceRow()
        XCTAssertEqual(chart.currentRow,1)
        XCTAssertFalse(chart.rightToLeft)
        XCTAssertFalse(chart.rightSide)
    }

    func testNoStitchCellsSkippedAndUnknownCellsBlock() {
        var chart=KnittingChart(name:"Lace",rows:2,columns:3)
        chart.cells=["knit","none","knit","","knit","knit"]
        XCTAssertEqual(chart.activeColumns,[2,0])
        XCTAssertEqual(chart.currentInstruction,"Knit 1")
        XCTAssertTrue(chart.advanceStitch())
        XCTAssertEqual(chart.currentColumn,0)
        XCTAssertTrue(chart.advanceStitch())
        XCTAssertEqual(chart.currentRow,2)
        XCTAssertNil(chart.currentInstruction)
        XCTAssertFalse(chart.advanceStitch())
        XCTAssertEqual(chart.currentStitch,0)
    }

    func testWrongSideMeaningIsExplicit() {
        var chart=KnittingChart(name:"Lace",rows:2,columns:1)
        chart.cells=["knit","k2tog"];chart.currentRow=2
        XCTAssertNil(chart.currentInstruction)
        XCTAssertFalse(chart.advanceStitch())
        chart.legend[3].wrongSideInstruction="Purl 2 together, per this pattern"
        XCTAssertEqual(chart.currentInstruction,"Purl 2 together, per this pattern")
    }

    func testNonRepeatingChartCompletesAndCanGoBack() {
        var chart=KnittingChart(name:"Single",rows:1,columns:1)
        chart.cells=["knit"];chart.repeats=false
        XCTAssertTrue(chart.advanceStitch())
        XCTAssertTrue(chart.finished)
        XCTAssertNil(chart.currentColumn)
        chart.previousRow()
        XCTAssertFalse(chart.finished)
        XCTAssertEqual(chart.currentInstruction,"Knit 1")
    }

    func testChartValidationRejectsBrokenDimensionsCropAndSymbols() {
        var chart=KnittingChart(name:"Valid")
        XCTAssertNoThrow(try chart.validate())
        chart.cells.removeLast()
        XCTAssertThrowsError(try chart.validate())
        chart=KnittingChart(name:"Crop");chart.crop.left=0.5
        XCTAssertThrowsError(try chart.validate())
        chart=KnittingChart(name:"Unknown ID");chart.cells[0]="not-in-legend"
        XCTAssertThrowsError(try chart.validate())
    }

    func testRepeatingAndOnceOnlyReminders() {
        let repeating=RowNote(row:20,text:"Repeat ends",repeatEvery:20)
        for value in [20,40,60] { XCTAssertTrue(repeating.matches(value)) }
        for value in [0,1,19,21,39] { XCTAssertFalse(repeating.matches(value)) }
        let once=RowNote(row:12,text:"Change colour")
        XCTAssertTrue(once.matches(12));XCTAssertFalse(once.matches(24))
    }

    private var calendar: Calendar {
        var value=Calendar(identifier:.gregorian);value.timeZone=TimeZone(identifier:"Australia/Adelaide")!;return value
    }
    private func date(_ day:Int)->Date { calendar.date(from:DateComponents(year:2026,month:9,day:day,hour:12))! }

    func testStreakDeduplicatesActionsAndAllowsTodayNotYetKnitted() {
        var state=AppData()
        state.recordKnitting(at:date(19),calendar:calendar)
        state.recordKnitting(at:date(20),calendar:calendar)
        state.recordKnitting(at:date(20),calendar:calendar)
        XCTAssertEqual(state.knittingDays?.count,2)
        let today=KnittingStreak.totals(days:state.knittingDays!,now:date(21),calendar:calendar)
        XCTAssertEqual(today.current,2)
        XCTAssertEqual(today.best,2)
        XCTAssertEqual(KnittingStreak.totals(days:state.knittingDays!,now:date(22),calendar:calendar).current,0)
    }

    func testBestStreakSurvivesGap() {
        let stats=KnittingStreak.totals(days:["2026-09-15","2026-09-16","2026-09-17","2026-09-20"],now:date(20),calendar:calendar)
        XCTAssertEqual(stats.current,1);XCTAssertEqual(stats.best,3)
    }

    func testMediaTraversalRejectedAndNewBackupRetainsPhotos() throws {
        XCTAssertFalse(AppData.safeMediaName("../cover.jpg"))
        XCTAssertFalse(AppData.safeMediaName("/cover.jpg"))
        XCTAssertTrue(AppData.safeMediaName("cover.jpg"))
        let source=PurlBackup(data:AppData(),pdfs:[:],media:["cover.jpg":Data([255,216,255,0])])
        let decoded=try JSONDecoder().decode(PurlBackup.self,from:JSONEncoder().encode(source))
        XCTAssertEqual(decoded.media,source.media)
    }
}
