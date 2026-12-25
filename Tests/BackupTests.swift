import XCTest
#if SWIFT_PACKAGE
@testable import PurlBloomCore
#else
@testable import PurlBloom
#endif

/// The rules for automatic backups.
final class BackupTests: XCTestCase {
    func testAutomaticBackups() {
        func check(_ ok: Bool, _ what: String) { XCTAssertTrue(ok, what) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Australia/Adelaide")!
        let hour = 3600.0, day = 86400.0
        let noon = calendar.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: 12))!
        func name(_ log: BackupLog, _ date: Date, _ taken: Set<String> = []) -> String {
            log.fileName("Copy", at: date, calendar: calendar) { taken.contains($0) }
        }

        var log = BackupLog()
        check(!log.isDue(at: noon, every: hour), "Off until a folder is chosen")
        log.use(folder: Data([1]), name: "Backups")
        check(log.isOn && log.offered && log.isDue(at: noon, every: hour), "Due straight away")

        check(name(log, noon) == "Copy 2026-12-26.json", "Dated name")
        check(name(log, noon, ["Copy 2026-12-26.json"]) == "Copy 2026-12-26 (2).json", "Another device’s file is left alone")
        log.saved("Copy 2026-12-26.json", contents: "a", at: noon)
        check(name(log, noon + hour, ["Copy 2026-12-26.json"]) == "Copy 2026-12-26.json", "Same file through the day")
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
