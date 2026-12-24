import XCTest
#if SWIFT_PACKAGE
@testable import PurlBloomCore
#else
@testable import PurlBloom
#endif

final class WorkspaceTests: XCTestCase {
    private var calendar: Calendar { var cal=Calendar(identifier:.gregorian);cal.timeZone=TimeZone(identifier:"Australia/Adelaide")!;return cal }
    private func date(_ value:String)->Date { let f=ISO8601DateFormatter();return f.date(from:value)! }

    func testMigrationArchivesExistingPatternWithoutInventingPastSessions() throws {
        var project=KnittingProject(name:"Cardigan")
        project.clock=KnittingClock(accumulated:1800,startedAt:date("2026-09-20T10:00:00Z"))
        project.pattern=PatternGuide(filename:"old.pdf",displayName:"My pattern",pages:[],steps:[],warnings:[])
        var data=AppData(schemaVersion:2,projects:[project]);let now=date("2026-09-25T10:00:00Z")
        data.migrateWorkspace(at:now);data.migrateWorkspace(at:now.addingTimeInterval(10))
        XCTAssertEqual(data.patterns?.count,1);XCTAssertEqual(data.patterns?.first?.filename,"old.pdf")
        XCTAssertEqual(data.statisticsSince,now);XCTAssertEqual(data.projects[0].statisticsSessionStart,now)
        XCTAssertTrue((data.sessions ?? []).isEmpty);XCTAssertEqual(data.projects[0].clock.accumulated,1800)
        XCTAssertEqual(data.projects[0].counters.map(\.countsTowardStatistics),[true,false]);try data.validate()
    }
    func testRemovedShelfEntryDoesNotReappearOnNextLaunch() {
        var project=KnittingProject(name:"Project")
        project.pattern=PatternGuide(filename:"old.pdf",displayName:"Pattern",pages:[],steps:[],warnings:[])
        var data=AppData(schemaVersion:2,projects:[project]);data.migrateWorkspace()
        XCTAssertEqual(data.patterns?.count,1)
        data.patterns=[];data.migrateWorkspace()
        XCTAssertEqual(data.patterns?.count,0)
        XCTAssertEqual(data.allPatternFiles,["old.pdf"])
    }

    func testCounterSwitchKeepsOneProjectTimerAndOneSession() {
        let start=date("2026-09-21T00:00:00Z")
        var data=AppData(projects:[KnittingProject(name:"Neck and sleeves")]);data.migrateWorkspace(at:start)
        let before=data;data.projects[0].clock.resume(at:start);data.reconcileTimers(previous:before,at:start)
        let running=data;data.projects[0].selectNextCounter();data.reconcileTimers(previous:running,at:start.addingTimeInterval(1800))
        XCTAssertEqual(data.projects[0].clock.elapsed(at:start.addingTimeInterval(2400)),2400)
        XCTAssertEqual(data.projects[0].statisticsSessionStart,start);XCTAssertTrue((data.sessions ?? []).isEmpty)
        let old=data;data.projects[0].clock.pause(at:start.addingTimeInterval(2400));data.reconcileTimers(previous:old,at:start.addingTimeInterval(2400))
        let stopped=data;data.reconcileTimers(previous:stopped,at:start.addingTimeInterval(2500))
        XCTAssertEqual(data.sessions?.count,1);XCTAssertEqual(data.sessions?.first?.end.timeIntervalSince(start),2400)
    }
    func testWeeklyTimeSplitsAcrossSundayMidnight() {
        // Adelaide is UTC+9:30 here: 14:30Z is local Monday midnight.
        let start=date("2026-09-27T14:00:00Z"),end=date("2026-09-27T15:00:00Z")
        let data=AppData(sessions:[KnittingSession(projectID:UUID(),start:start,end:end)])
        let first=KnittingStatistics.summary(data:data,weekStart:start,now:end,calendar:calendar)
        let next=KnittingStatistics.summary(data:data,weekStart:end,now:end,calendar:calendar)
        XCTAssertEqual(first.seconds,1800);XCTAssertEqual(next.seconds,1800)
        XCTAssertEqual(first.end,next.start)
    }
    func testDSTWeekUsesCalendarBoundary() {
        let interval=KnittingStatistics.week(containing:date("2026-10-04T05:00:00Z"),calendar:calendar)
        XCTAssertEqual(interval.duration,7*24*3600-3600)
    }
    func testActiveSessionIncludedOnceInCurrentWeek() {
        let start=date("2026-09-21T00:00:00Z")
        var p=KnittingProject(name:"Sweater");p.clock.resume(at:start);p.statisticsSessionStart=start
        let d=AppData(projects:[p])
        XCTAssertEqual(KnittingStatistics.summary(data:d,weekStart:start,now:start.addingTimeInterval(3600),calendar:calendar).seconds,3600)
    }
    func testWeeklyRowsExcludeRepeatsAndRespectUndo() throws {
        var p=KnittingProject(name:"Test");p.counters=[RowCounter(name:"Rows",countsTowardStatistics:true),RowCounter(name:"Repeats",countsTowardStatistics:false)]
        var d=AppData(projects:[p]);let now=date("2026-09-21T00:00:00Z")
        for _ in 0..<4 { try d.applyCounterChange(projectID:p.id,counterID:p.counters[0].id,delta:1,now:now) }
        try d.applyCounterChange(projectID:p.id,counterID:p.counters[0].id,delta:-1,now:now)
        try d.applyCounterChange(projectID:p.id,counterID:p.counters[1].id,delta:1,now:now)
        XCTAssertEqual(KnittingStatistics.summary(data:d,weekStart:now,now:now,calendar:calendar).rows,3)
    }
    func testVersionThreeBackupRoundTripsLibraryAndStash() throws {
        let yarn=YarnEntry(name:"Pure Silk",brand:"Knitting for Olive",colourway:"Baby pink",skeins:2.5,photoFilename:"yarn.jpg")
        let pattern=SavedPattern(title:"Scarf",filename:"pattern.pdf",imageFilename:"cover.jpg")
        let data=AppData(patterns:[pattern],yarns:[yarn],preferences:UserPreferences(name:"Jan",sundayReminder:true))
        let archive=PurlBackup(data:data,pdfs:["pattern.pdf":Data("%PDF-test".utf8)],media:["yarn.jpg":Data([1]),"cover.jpg":Data([2])])
        let loaded=try JSONDecoder().decode(PurlBackup.self,from:JSONEncoder().encode(archive))
        XCTAssertEqual(loaded.data,data);XCTAssertEqual(Set(loaded.data.allMediaFiles),["cover.jpg","yarn.jpg"]);try loaded.data.validate()
        XCTAssertEqual(loaded.data.yarns?.first?.gramsRemaining,125)
    }
    func testImagePatternIncludedInBackupEvenWithoutThumbnailField() throws {
        let d=AppData(patterns:[SavedPattern(title:"Chart",filename:"chart.jpg")])
        XCTAssertTrue(d.allMediaFiles.contains("chart.jpg"));try d.validate()
    }
    func testLibraryAndYarnRejectUnsafeOrInvalidData() {
        XCTAssertThrowsError(try AppData(patterns:[SavedPattern(title:"Bad",filename:"../pattern.pdf")]).validate())
        XCTAssertThrowsError(try AppData(yarns:[YarnEntry(name:"Bad",skeins:-1)]).validate())
    }
    func testGridDetectorFindsTwentyRowsWithPageMargins() {
        let image=gridRaster(rows:20,columns:10,margin:12)
        let grid=ChartRecognition.grid(in:image)
        XCTAssertEqual(grid?.rows,20);XCTAssertEqual(grid?.columns,10)
        XCTAssertEqual(grid?.crop.left ?? 0,12.0/Double(image.width),accuracy:0.01)
    }
    func testNoGridReturnsNilInsteadOfInventingDimensions() {
        XCTAssertNil(ChartRecognition.grid(in:ChartRaster(width:100,height:100,rgba:Array(repeating:255,count:40000))))
    }
    func testColourScanGroupsRepeatedCellsAndKeepsBottomFirst() throws {
        var image=gridRaster(rows:2,columns:3,margin:0)
        fill(&image,left:2,top:2,width:16,height:16,rgb:[255,120,170])
        fill(&image,left:22,top:2,width:16,height:16,rgb:[255,120,170])
        fill(&image,left:42,top:22,width:16,height:16,rgb:[255,120,170])
        let result=try ChartRecognition.scan(image,rows:2,columns:3,mode:.colours)
        XCTAssertEqual(result.groups.count,2);XCTAssertEqual(result.cells[2],result.cells[3]);XCTAssertEqual(result.cells[3],result.cells[4])
        XCTAssertNotEqual(result.cells[0],result.cells[2]);XCTAssertTrue(result.groups.allSatisfy{$0.symbol.instruction.isEmpty})
    }
    func testSymbolScanSeparatesOppositeDiagonalsAndBlanks() throws {
        var image=gridRaster(rows:2,columns:3,margin:0)
        for j in 5...14 {
            for dx in 0...1 {
                fill(&image,left:j+dx,top:j,width:1,height:1,rgb:[0,0,0])
                fill(&image,left:20+j+dx,top:19-j,width:1,height:1,rgb:[0,0,0])
                fill(&image,left:40+j+dx,top:20+j,width:1,height:1,rgb:[0,0,0])
            }
        }
        let result=try ChartRecognition.scan(image,rows:2,columns:3,mode:.symbols)
        XCTAssertEqual(result.groups.count,3);XCTAssertEqual(result.cells[2],result.cells[3]);XCTAssertNotEqual(result.cells[3],result.cells[4])
    }
    func testScanRejectsTinyOrMalformedImage() {
        XCTAssertThrowsError(try ChartRecognition.scan(ChartRaster(width:10,height:10,rgba:[0]),rows:1,columns:1,mode:.symbols))
        XCTAssertThrowsError(try ChartRecognition.scan(gridRaster(rows:2,columns:2,margin:0),rows:100,columns:100,mode:.symbols))
    }
    func testCropPreservesChosenPixelRegion() throws {
        var image=ChartRaster(width:20,height:20,rgba:Array(repeating:255,count:1600))
        fill(&image,left:10,top:0,width:10,height:10,rgb:[250,100,150])
        let crop=try image.cropped(ChartCrop(left:0.5,top:0,width:0.5,height:0.5))
        XCTAssertEqual(crop.width,10);XCTAssertEqual(crop.height,10);XCTAssertEqual(crop.rgb(x:0,y:0),[250,100,150])
    }
    private func gridRaster(rows:Int,columns:Int,margin:Int)->ChartRaster {
        let w=columns*20+2*margin+1,h=rows*20+2*margin+1
        var image=ChartRaster(width:w,height:h,rgba:Array(repeating:255,count:w*h*4))
        for row in 0...rows { fill(&image,left:margin,top:margin+row*20,width:columns*20+1,height:1,rgb:[0,0,0]) }
        for col in 0...columns { fill(&image,left:margin+col*20,top:margin,width:1,height:rows*20+1,rgb:[0,0,0]) }
        return image
    }
    private func fill(_ image:inout ChartRaster,left:Int,top:Int,width:Int,height:Int,rgb:[UInt8]) {
        for y in top..<(top+height) { for x in left..<(left+width) {
            let index=(y*image.width+x)*4;image.rgba[index]=rgb[0];image.rgba[index+1]=rgb[1];image.rgba[index+2]=rgb[2]
        } }
    }
}

final class CounterTapTests: XCTestCase {
    func testTapRecordsEachCounterAndSurvivesSave() throws {
        let project = KnittingProject(name: "Cardigan")
        var data = AppData(projects: [project])
        let now = Date(timeIntervalSince1970: 10000)
        try data.applyCounterChange(projectID: project.id, counterID: project.counters[0].id, delta: 1, now: now)
        XCTAssertEqual(data.projects[0].counters[0].lastTap, CounterTap(date: now, delta: 1))
        XCTAssertNil(data.projects[0].counters[1].lastTap)
        try data.applyCounterChange(projectID: project.id, counterID: project.counters[0].id, delta: -1, now: now.addingTimeInterval(60))
        let restored = try JSONDecoder().decode(AppData.self, from: JSONEncoder().encode(data))
        XCTAssertEqual(restored.projects[0].counters[0].lastTap, CounterTap(date: now.addingTimeInterval(60), delta: -1))
        try restored.validate()
    }

    func testOldCounterDecodesWithoutInventedTap() throws {
        let json = "{\"id\":\"\(UUID().uuidString)\",\"name\":\"Rows\",\"value\":12}"
        let counter = try JSONDecoder().decode(RowCounter.self, from: Data(json.utf8))
        XCTAssertEqual(counter.value, 12)
        XCTAssertNil(counter.lastTap)
    }

    func testElapsedLabelsAndClockMovingBackwards() {
        let now = Date(timeIntervalSince1970: 10000)
        let tap = CounterTap(date: now, delta: 1)
        XCTAssertEqual(tap.label(at: now.addingTimeInterval(-60)), "Last tapped + · just now")
        XCTAssertEqual(tap.label(at: now.addingTimeInterval(59)), "Last tapped + · just now")
        XCTAssertEqual(tap.label(at: now.addingTimeInterval(60)), "Last tapped + · 1 minute ago")
        XCTAssertEqual(tap.label(at: now.addingTimeInterval(600)), "Last tapped + · 10 minutes ago")
        XCTAssertEqual(CounterTap(date: now, delta: -1).label(at: now), "Last tapped − · just now")
    }
}

final class SizeSelectionTests: XCTestCase {
    let medium = PatternSizing(order: "XS, S, M, L, XL", selection: "M")

    func testSizesAndGroups() {
        XCTAssertEqual(medium.render("CO 80 (84, 88, 92, 96) sts."), "CO 88 sts.")
        XCTAssertEqual(medium.render("K5 (6) 7 (8) 9, P2[3,4,5,6]."), "K7, P4.")
        XCTAssertEqual(medium.render("K5 (6, 7) [8, 9], then 2/3/4/5/6 rows"), "K7, then 4 rows")
        XCTAssertEqual(medium.render("Work 1 (1.5) 2 (2.5) 3 cm."), "Work 2 cm.")
        XCTAssertEqual(medium.render("🧶 10 (12 14 16 18) stitches"), "🧶 14 stitches")
        XCTAssertEqual(medium.render("K(1, 2, 3, 4, 5)"), "K3")
    }

    func testNoGuessing() {
        for text in ["K1, P2, K3, P4, K5", "Rows 1–5 (RS): (K2, P2) 5 times",
                     "K2 (3,4,5) sts", "10 (12,14,16,18,20)", "3/4 sleeve, 3.5 mm", "3 (4) 5 (6) 7 (8)"] {
            XCTAssertEqual(medium.render(text), text)
        }
        let group = "40 (44, 48)"
        XCTAssertEqual(PatternSizing(order: "S M L").render(group), group)
        XCTAssertEqual(PatternSizing(order: "S M M", selection: "M").render(group), group)
        XCTAssertEqual(PatternSizing(order: "1 2 3", selection: "2").render(group), "44")
        XCTAssertEqual(PatternSizing(order: "S M", selection: "M").render("1/2"), "1/2")
    }

    func testSuggestionRequiresSelection() {
        let option = PatternSizing.suggested([PatternPage(number: 1, text: "SIZES:\nXS (S) M (L) XL", usedOCR: true)])
        XCTAssertEqual(option.labels, medium.labels)
        XCTAssertNil(option.selected)
    }

    func testExistingGuideAndLiveRow() throws {
        var p = KnittingProject(name: "Example")
        let text = "Row 1: K1 (2) 3 (4) 5.\nRow 2: P6 (7) 8 (9) 10."
        let step = GuideStep(title: "Yoke", instruction: text, pageNumber: 1)
        p.pattern = PatternGuide(filename: "a", displayName: "a", pages: [], steps: [step], warnings: [], sizeNote: "old")
        p.alignGuide(select: true)
        let old = try JSONDecoder().decode(KnittingProject.self, from: JSONEncoder().encode(p))
        XCTAssertEqual(old.currentInstruction, "K1 (2) 3 (4) 5.")
        p.pattern?.sizing = medium
        XCTAssertEqual(p.liveRow, "Row 1 · K3.")
        var data = AppData(projects: [p])
        try data.countFromControl(projectID: p.id, counterID: XCTUnwrap(p.guideCounter?.id), delta: 1)
        p = try JSONDecoder().decode(KnittingProject.self, from: JSONEncoder().encode(data.projects[0]))
        XCTAssertEqual(p.liveRow, "Row 2 · P8.")
        p.pattern?.sizing?.selection = "XL"
        XCTAssertEqual(p.liveRow, "Row 2 · P10.")
        p.pattern?.sizing?.selection = nil
        XCTAssertEqual(p.liveRow, "Row 2 · P6 (7) 8 (9) 10.")
        XCTAssertEqual(p.pattern?.active?.instruction, text)
        XCTAssertEqual(p.pattern?.sizeNote, "old")
    }

    func testCastTarget() {
        let step = GuideStep(title:"Cast on", instruction:"Cast on 24 (26, 28, 30, 32) sts.", pageNumber:1, castOn: CastOn())
        XCTAssertEqual(medium.castTarget(step), 28)
        XCTAssertNil(step.castOn?.target)
    }
}

extension SizeSelectionTests {
    func testPDFScanToGuide() throws {
        let pages = [PatternPage(number: 1, text: """
            SWEATER
            Sizes: XS (S) M (L) XL
            INSTRUCTIONS
            Cast on 60 (64) 68 (72) 76 stitches.
            Row 1: K1 (2) 3 (4) 5, purl to end.
            Row 2: Purl.
            """, usedOCR: false)]
        let draft = PatternPlan.make(pages: pages, charts: [])
        var options = PatternSizing.suggested(pages)
        options.selection = "M"
        let cast = try XCTUnwrap(draft.steps.first(where: { $0.castOn != nil }))
        XCTAssertEqual(options.castTarget(cast), 68)
        let first = try XCTUnwrap(draft.steps.first(where: { $0.instruction.contains("Row 1") }))
        XCTAssertEqual(PatternPlan.rowText(options.render(first.instruction), row: 1), "K3, purl to end.")
    }
    func testUnitRunsAndNumberedAlternatives() {
        let options = PatternSizing(order:"1, 2, 3", selection:"3")
        XCTAssertEqual(options.render("Cast on 40-44-48 sts, work 6 (8:10) rounds."), "Cast on 48 sts, work 10 rounds.")
        XCTAssertEqual(options.render("2026-12-20, rows 1–3, (k2, p2) twice."), "2026-12-20, rows 1–3, (k2, p2) twice.")
        XCTAssertEqual(options.render("K1 (2, 3, 4), K5 (6, 7)."), "K1 (2, 3, 4), K7.")
    }
}

extension WorkspaceTests {
    func testColourwayIdentityAndStock() throws {
        var yarn = YarnEntry.starters[0]
        yarn.stockGrams=12.5
        yarn.colourway="Blush"
        yarn.dyeLot="123"
        yarn.projectID=UUID()
        yarn.photoFilename="photo"
        let decoded = try JSONDecoder().decode(YarnEntry.self,from:JSONEncoder().encode(yarn))
        XCTAssertEqual(decoded.skeins,0.5)
        XCTAssertEqual(decoded.gramsRemaining,12.5)
        let copy = decoded.colourCopy()
        XCTAssertNotEqual(copy.id,yarn.id)
        XCTAssertEqual(copy.brand,yarn.brand)
        XCTAssertEqual(copy.metresPerSkein,150)
        XCTAssertEqual(copy.colourway,"")
        XCTAssertEqual(copy.dyeLot,"")
        XCTAssertNil(copy.projectID)
        XCTAssertNil(copy.photoFilename)
        XCTAssertEqual(YarnEntry.catalogue([copy,yarn]).count,2)
        yarn.stockGrams=0
        XCTAssertEqual(yarn.skeins,0)
    }
    func testYarnImport() throws {
        let json = #"{"yarns":{"1":{"id":1,"name":"Sample","yarn_company":{"name":"Brand"},"yarn_weight":{"name":"DK"},"grams":50,"yardage":100,"yarn_fibers":[{"fiber_type":{"name":"Silk"},"percentage":100}]}}}"#
        let rows = try YarnLookup.parse(Data(json.utf8))
        let entry = YarnLookup.entry(try XCTUnwrap(rows.first))
        XCTAssertEqual(entry.brand,"Brand")
        XCTAssertEqual(entry.weight,"DK")
        XCTAssertEqual(entry.gramsPerSkein,50)
        XCTAssertEqual(entry.fibre,"100% Silk")
        XCTAssertEqual(entry.metresPerSkein,91)
        XCTAssertTrue(try YarnLookup.parse(Data(#"{"yarns":[]}"#.utf8)).isEmpty)
    }
    func testPastedListing() throws {
        let item = try XCTUnwrap(YarnLookup.pasted("Weight\nLace ?\nMeterage\n164 yards (150 meters)\nUnit weight\n25 grams\nFibers\n74% Alpaca\n26% Silk",base:YarnEntry()))
        XCTAssertEqual(item.metresPerSkein,150)
        XCTAssertEqual(item.gramsPerSkein,25)
        XCTAssertEqual(item.weight,"Lace")
        XCTAssertEqual(item.fibre,"74% Alpaca, 26% Silk")
        XCTAssertNil(YarnLookup.pasted("No match",base:item))
    }

    func testGreetingUsesOnlyAChosenName() {
        XCTAssertEqual(UserPreferences().name, "")
        XCTAssertEqual(UserPreferences.greeting(hour: 9, name: nil), "Good morning")
        XCTAssertEqual(UserPreferences.greeting(hour: 13, name: "  "), "Good afternoon")
        XCTAssertEqual(UserPreferences.greeting(hour: 20, name: "Fern"), "Good evening, Fern")
    }

    func testMoreSizeLists() {
        func suggest(_ text: String) -> [String] {
            PatternSizing.suggested([PatternPage(number: 1, text: text, usedOCR: false)]).labels
        }
        XCTAssertEqual(suggest("Sizes: S-M-L-XL"), ["S", "M", "L", "XL"])
        XCTAssertEqual(suggest("Sizes: XS – S – M"), ["XS", "S", "M"])
        XCTAssertEqual(suggest("Sizes: Small (Medium, Large)"), ["Small", "Medium", "Large"])
        XCTAssertEqual(suggest("Sizes: Extra Small (Small, Medium, Large, X-Large, XX-Large)"), ["XS", "Small", "Medium", "Large", "XL", "XXL"])
        XCTAssertEqual(suggest("Sizes: 34 (36, 38, 40) in"), ["34", "36", "38", "40"])
        XCTAssertEqual(suggest("Sizes: 86 (92, 98) cm bust"), ["86", "92", "98"])
        // A range leaves sizes out, and prose isn't a list.
        XCTAssertEqual(suggest("Sizes: XS-XL"), [])
        XCTAssertEqual(suggest("Sizing: work in the round"), [])
    }

    func testFractionsFollowTheChosenSize() {
        let medium = PatternSizing(order: "S, M, L", selection: "M")
        XCTAssertEqual(medium.render("Knit 5½ (6, 6½) inches"), "Knit 6 inches")
        XCTAssertEqual(medium.render("Knit 5 (5½, 6) inches"), "Knit 5½ inches")
        XCTAssertEqual(medium.render("Knit 5 ½ (6 ½, 7) inches"), "Knit 6 ½ inches")
        XCTAssertEqual(PatternSizing(order: "S, M, L", selection: "L").render("½ (¾, 1) skein"), "1 skein")
        XCTAssertEqual(medium.render("Knit 5½ (6) inches"), "Knit 5½ (6) inches")
        XCTAssertEqual(medium.render("Cast on 80 (84, 88) sts"), "Cast on 84 sts")
    }

    // MARK: Saving, opening and totals

    private func assertSaves(_ data: AppData, with encoder: inout SaveEncoder, line: UInt = #line) throws {
        let saved = try JSONDecoder().decode(AppData.self, from: encoder.encode(data))
        XCTAssertEqual(saved, data, line: line)
    }

    func testSavingKeepsEveryRowAsHistoryChanges() throws {
        var data = AppData()
        var encoder = SaveEncoder()
        try assertSaves(data, with: &encoder)
        data.projects = [KnittingProject(name: "Café “rows”:[]}")]
        data.migrateWorkspace(at: Date(timeIntervalSince1970: 0))
        data.rowEvents = []
        try assertSaves(data, with: &encoder)
        data.rowEvents = nil
        let id = data.projects[0].id
        let sources = [data.projects[0].counters[0].id, data.projects[0].counters[1].id]
        for row in 1...600 {
            data.logRows(
                projectID: id, sourceID: sources[row % 2], delta: 1, at: Date(timeIntervalSince1970: Double(row) * 61.7))
            if [1, 2, 255, 256, 257, 511, 512, 513, 600].contains(row) { try assertSaves(data, with: &encoder) }
        }
        // Undo, a change deep in the history, fewer rows, an unmatched undo, a restored backup and no rows at all.
        data.logRows(projectID: id, sourceID: sources[0], delta: -1)
        XCTAssertEqual(data.rowEvents?.count, 599)
        try assertSaves(data, with: &encoder)
        data.rowEvents?.remove(at: 3)
        try assertSaves(data, with: &encoder)
        data.rowEvents?.removeLast(100)
        try assertSaves(data, with: &encoder)
        data.logRows(projectID: id, sourceID: UUID(), delta: -1)
        try assertSaves(data, with: &encoder)
        data.rowEvents = data.rowEvents?.map {
            RowEvent(projectID: $0.projectID, sourceID: $0.sourceID, date: $0.date, delta: 1)
        }
        try assertSaves(data, with: &encoder)
        data.rowEvents = nil
        try assertSaves(data, with: &encoder)
        data.logRows(projectID: id, sourceID: sources[0], delta: 1)
        try assertSaves(data, with: &encoder)
    }

    func testSavingALongHistoryAgainIsMuchQuicker() throws {
        var data = AppData()
        let (project, counter) = (UUID(), UUID())
        data.rowEvents = (0..<20_000).map {
            RowEvent(projectID: project, sourceID: counter, date: Date(timeIntervalSince1970: Double($0) * 60), delta: 1)
        }
        var encoder = SaveEncoder()
        var start = Date()
        _ = try encoder.encode(data)
        let first = Date().timeIntervalSince(start)
        data.logRows(projectID: project, sourceID: counter, delta: 1)
        start = Date()
        let bytes = try encoder.encode(data)
        XCTAssertLessThan(Date().timeIntervalSince(start), first / 2)
        XCTAssertEqual(try JSONDecoder().decode(AppData.self, from: bytes), data)
    }

    func testOpeningKeepsTheChosenCounter() throws {
        var project = KnittingProject(name: "Socks")
        let step = GuideStep(title: "Leg", instruction: "Knit", pageNumber: 1)
        project.pattern = PatternGuide(filename: "a.pdf", displayName: "A", pages: [], steps: [step], warnings: [])
        let repeats = project.counters[1].id
        project.chooseCounter(repeats)
        project.openGuide()
        XCTAssertEqual(project.selectedCounter?.id, repeats)
        // Without a choice, or once that counter has gone, the guide's counter comes first.
        project.selectedCounterID = nil
        project.openGuide()
        XCTAssertEqual(project.selectedCounterID, project.guideCounter?.id)
        project.selectedCounterID = UUID()
        project.openGuide()
        XCTAssertEqual(project.selectedCounterID, project.guideCounter?.id)
    }

    func testALongSectionNameStillMakesAValidCounter() throws {
        var project = KnittingProject(name: "Shawl", counters: [])
        project.counters = [RowCounter(name: "Repeats", countsTowardStatistics: false)]
        let step = GuideStep(title: String(repeating: "Lace ", count: 80), instruction: "Knit", pageNumber: 1)
        project.pattern = PatternGuide(filename: "a.pdf", displayName: "A", pages: [], steps: [step], warnings: [])
        project.alignGuide(select: true)
        XCTAssertEqual(project.counters.count, 2)
        XCTAssertNoThrow(try AppData(projects: [project]).validate())
    }

    func testProjectTotalIncludesRowsEnteredByHand() throws {
        var project = KnittingProject(name: "Blanket")
        project.counters[0].value = 120
        let (id, counter) = (project.id, project.counters[0].id)
        var data = AppData(projects: [project])
        XCTAssertEqual(data.totalRows(projectID: id), 120)
        try data.countFromControl(projectID: id, counterID: counter, delta: 1)
        XCTAssertEqual(data.totalRows(projectID: id), 121)
        // After the counter is set back for a second piece, the rows counted by tapping remain.
        for _ in 0..<3 { try data.countFromControl(projectID: id, counterID: counter, delta: 1) }
        data.projects[0].counters[0].value = 0
        XCTAssertEqual(data.totalRows(projectID: id), 4)
        XCTAssertEqual(data.totalRows(projectID: UUID()), 0)
    }

    func testProjectTotalDoesNotCountTheRowBeingKnitted() throws {
        var project = KnittingProject(name: "Hat")
        project.counters = [RowCounter(name: "Brim", countsTowardStatistics: true)]
        let step = GuideStep(title: "Brim", instruction: "Knit", pageNumber: 1, rowGoal: 10)
        project.pattern = PatternGuide(filename: "a.pdf", displayName: "A", pages: [], steps: [step], warnings: [])
        project.alignGuide(select: true)
        var data = AppData(projects: [project])
        for _ in 0..<3 { try data.workRow(projectID: project.id, stepID: step.id, delta: 1) }
        XCTAssertEqual(data.projects[0].counters[0].value, 4)
        XCTAssertEqual(data.totalRows(projectID: project.id), 3)
    }

    func testSkeinsAreShownInFull() {
        let uk = Locale(identifier: "en_GB")
        let expected: [(Double, String)] = [
            (1, "1 skein"), (0, "0 skeins"), (1.25, "1.25 skeins"), (12.5, "12.5 skeins"), (125, "125 skeins"),
            (0.999, "1 skein"), (1.01, "1.01 skeins"),
        ]
        for (skeins, text) in expected { XCTAssertEqual(YarnEntry(skeins: skeins).skeinsText(locale: uk), text) }
    }
}
