import XCTest
#if SWIFT_PACKAGE
@testable import PurlBloomCore
#else
@testable import PurlBloom
#endif

/// The rules for automatic backups.
final class BackupTests: XCTestCase {
    func testRunningBackupPreservesSelectedCounterAndClosesOneSession() throws {
        let start = Date(timeIntervalSince1970: 1_780_000_000)
        var p = KnittingProject(name: "Sleeves")
        p.selectedCounterID = p.counters[1].id
        p.pattern = PatternGuide(filename: "work.pdf", displayName: "Work", pages: [],
                                 steps: [GuideStep(title: "Body", instruction: "Knit", pageNumber: 1, rowsWorked: 3)], warnings: [])
        p.clock = KnittingClock(accumulated: 30, startedAt: start)
        p.statisticsSessionStart = start
        let original = AppData(projects: [p], statisticsSince: start)
        let saved = try original.backupSnapshot(at: start + 45)
        XCTAssertTrue(original.projects[0].clock.isRunning)
        XCTAssertNil(original.sessions)
        XCTAssertEqual(saved.sessions?.map(\.duration), [45])
        XCTAssertEqual(saved.projects[0].clock.accumulated, 75)
        XCTAssertFalse(saved.projects[0].clock.isRunning)
        XCTAssertNil(saved.projects[0].statisticsSessionStart)
        for version in 1...3 {
            let backup = PurlBackup(format: "PurlBloom-\(version)", data: saved,
                                    pdfs: ["work.pdf": Data("%PDF-1.7\n%%EOF".utf8)])
            var archive = try JSONDecoder().decode(PurlBackup.self, from: JSONEncoder().encode(backup))
            try archive.prepareForRestore()
            XCTAssertEqual(archive.data.projects[0].selectedCounterID, p.selectedCounterID)
            XCTAssertEqual(archive.data.projects[0].guideRow, 4)
            XCTAssertEqual(archive.data.sessions, saved.sessions)
        }
    }

    func testIncompleteBackupFailsBeforeRestore() throws {
        var p = KnittingProject(name: "Sampler")
        p.coverFilename = "cover.jpg"
        let data = AppData(projects: [p], patterns: [SavedPattern(title: "Swatch", filename: "work.pdf")])
        var backup = PurlBackup(data: data, pdfs: ["work.pdf": Data("broken".utf8)], media: ["cover.jpg": Data([1])])
        XCTAssertThrowsError(try backup.prepareForRestore())
        backup.pdfs["work.pdf"] = Data("%PDF-1.4\n%%EOF".utf8)
        backup.media = ["cover.jpg": Data()]
        XCTAssertThrowsError(try backup.validateFiles())
        backup.media = nil
        XCTAssertThrowsError(try backup.prepareForRestore())
        backup.media = ["cover.jpg": Data([1])]
        backup.pdfs = [:]
        backup.media = [:]
        XCTAssertThrowsError(try backup.validateFiles(), "Missing without saying so")
        backup.missing = ["cover.jpg", "work.pdf"]
        var partial = backup
        XCTAssertNoThrow(try partial.prepareForRestore(), "Everything else still comes back")
        backup.media = ["cover.jpg": Data()]
        XCTAssertThrowsError(try backup.validateFiles(), "Present but empty")
        backup.media = ["cover.jpg": Data([1])]
        backup.format = "PurlBloom-4"
        XCTAssertThrowsError(try backup.prepareForRestore())
    }

    func testAutomaticBackups() {
        func check(_ ok: Bool, _ what: String) { XCTAssertTrue(ok, what) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Australia/Adelaide")!
        let hour = 3600.0, day = 86400.0
        let noon = calendar.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: 12))!
        func name(_ log: BackupLog, _ date: Date, _ taken: Set<String> = []) -> String {
            log.newFileName("Copy", at: date, calendar: calendar) { taken.contains($0) }
        }

        var log = BackupLog()
        check(!log.isDue(at: noon, every: hour), "Off until a folder is chosen")
        log.use(folder: Data([1]), name: "Backups")
        check(log.isOn && log.offered && log.isDue(at: noon, every: hour), "Due straight away")

        check(name(log, noon) == "Copy 2026-12-26.json", "Dated name")
        check(name(log, noon, ["Copy 2026-12-26.json"]) == "Copy 2026-12-26 (2).json", "Another device’s file is left alone")
        log.saved("Copy 2026-12-26.json", contents: "a", at: noon)
        func action(_ next: String, _ disk: String?, _ date: Date) -> BackupLog.Action {
            log.action(for: next, onDisk: disk, at: date, calendar: calendar)
        }
        check(action("b", "a", noon + hour) == .replace, "Update our own daily copy")
        check(action("a", "a", noon + day) == .unchanged, "Skip only a verified identical copy")
        check(action("b", "a", noon + day) == .create, "Keep yesterday’s file")
        check(action("a", nil, noon) == .create, "Replace a missing copy with a fresh file")
        check(action("a", "foreign", noon) == .create && action("b", "foreign", noon) == .create,
              "A damaged or replaced file is neither current nor safe to overwrite")
        check(name(log, noon, ["Copy 2026-12-26.json"]) == "Copy 2026-12-26 (2).json", "Keep the other file")
        log.copies[0].contents = nil // A log from 2.8
        var upgraded = try! JSONDecoder().decode(BackupLog.self, from: JSONEncoder().encode(log))
        upgraded.saved("Tomorrow.json", contents: "b", at: noon + day)
        check(upgraded.copies.map(\.contents) == ["a", "b"], "Remember which copies are safe to prune")
        check(name(log, noon + day) == "Copy 2026-12-27.json", "New file the next day")
        check(!log.isDue(at: noon + 60, every: hour) && log.isDue(at: noon + hour, every: hour), "Waits between copies")
        check(log.isDue(at: noon - day, every: hour), "A clock set back doesn’t stop backups")

        log.saved("Copy 2026-12-26.json", contents: "b", at: noon + hour)
        check(log.copies.count == 1 && log.contents == "b", "Replaced, not added")
        for n in 1...8 { log.saved(name(log, noon + day * Double(n)), contents: "\(n)", at: noon + day * Double(n)) }
        check(log.surplus(keeping: 7).map(\.name) == ["Copy 2026-12-26.json", "Copy 2026-12-27.json"], "Oldest go first")
        check(log.surplus(keeping: 0).count == 8, "The newest always stays")

        let bad = noon + day * 9
        log.failed("Gone", at: bad)
        log.failed("Still gone", at: bad + hour)
        check(log.failingSince == bad && log.problem == "Still gone", "Remembers when trouble began")
        check(log.isDue(at: bad + hour + 1, every: hour), "Tries again each time")
        check(!log.shouldWarn(at: bad + hour) && log.shouldWarn(at: bad + day), "Speaks up after a day")
        log.warned = bad + day
        check(!log.shouldWarn(at: bad + 2 * day) && log.shouldWarn(at: bad + 8 * day), "Then once a week")
        let saved = try! JSONDecoder().decode(BackupLog.self, from: JSONEncoder().encode(log))
        check(saved == log, "Kept between launches")
        log.succeeded(at: bad + 9 * day)
        check(log.problem == nil && log.failingSince == nil && log.warned == nil, "Recovers")
        log.turnOff()
        check(!log.isOn && log.offered && log.copies.isEmpty, "Off, and not offered again")
    }
}
