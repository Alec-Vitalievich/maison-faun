import Foundation

/// What automatic backups have done so far. It stays on this device and isn’t part of a backup.
/// This file is the same in Petal Study, Relevé, Cygne Élégant and Maison Faun. Make new properties optional.
struct BackupLog: Codable, Equatable {
    struct Copy: Codable, Equatable {
        var name: String
        var date: Date
        // Older logs recorded a digest for the newest copy only.
        var contents: String?
    }
    /// Remembers the chosen folder, even if it moves. Nil when automatic backups are off.
    var folder: Data?
    var folderName = ""
    /// The files this app wrote, oldest first. It never replaces or removes any other file.
    var copies: [Copy] = []
    /// Identifies what the newest copy holds, so an unchanged app isn’t saved again.
    var contents: String?
    var checked: Date?
    var problem: String?
    var failingSince: Date?
    var warned: Date?
    var offered = false

    var isOn: Bool { folder != nil }

    mutating func use(folder: Data, name: String) {
        self = BackupLog(folder: folder, folderName: name, offered: true)
    }
    mutating func turnOff() { self = BackupLog(offered: true) }

    /// After a problem it tries again each time.
    func isDue(at now: Date, every seconds: TimeInterval) -> Bool {
        guard isOn else { return false }
        guard problem == nil, let checked, checked <= now else { return true }
        return now.timeIntervalSince(checked) >= seconds
    }
    enum Action { case unchanged, replace, create }

    /// A name in a shared folder is not proof that the file is still ours.
    func action(for snapshot: String, onDisk: String?, at now: Date, calendar: Calendar = .current) -> Action {
        guard let last = copies.last, let contents, contents == onDisk else { return .create }
        if snapshot == contents { return .unchanged }
        return calendar.isDate(last.date, inSameDayAs: now) ? .replace : .create
    }

    func newFileName(_ title: String, at now: Date, calendar: Calendar = .current, taken: (String) -> Bool) -> String {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let day = gregorian.dateComponents([.year, .month, .day], from: now)
        let base = title + String(format: " %04d-%02d-%02d", day.year ?? 0, day.month ?? 0, day.day ?? 0)
        var name = base + ".json", number = 2
        // Someone else’s file, such as one from another iPhone, keeps its name.
        while taken(name) || copies.contains(where: { $0.name == name }) {
            name = base + " (\(number)).json"
            number += 1
        }
        return name
    }
    mutating func saved(_ name: String, contents: String, at now: Date) {
        if let last = copies.indices.last, copies[last].contents == nil {
            copies[last].contents = self.contents
        }
        copies.removeAll { $0.name == name }
        copies.append(Copy(name: name, date: now, contents: contents))
        self.contents = contents
        succeeded(at: now)
    }
    mutating func succeeded(at now: Date) {
        checked = now
        problem = nil
        failingSince = nil
        warned = nil
    }
    mutating func failed(_ reason: String, at now: Date) {
        problem = reason
        failingSince = failingSince ?? now
    }
    func surplus(keeping count: Int) -> [Copy] { Array(copies.dropLast(max(1, count))) }

    /// A folder can be out of reach for a moment, so it waits a day before saying anything, then a week between reminders.
    func shouldWarn(at now: Date) -> Bool {
        guard isOn, let failingSince, now.timeIntervalSince(failingSince) >= 86400 else { return false }
        return warned.map { now.timeIntervalSince($0) >= 7 * 86400 } ?? true
    }
}
