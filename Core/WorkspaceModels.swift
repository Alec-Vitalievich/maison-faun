import Foundation

struct SavedPattern: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var designer = ""
    var category = ProjectIcon.other
    var difficulty = ""
    var notes = ""
    var createdAt = Date()
    var filename: String
    var imageFilename: String? = nil
    var guide: PatternGuide? = nil
    /// Checked charts that belong to the saved guide.
    var charts: [KnittingChart]? = nil
    /// Something to show and to name projects after, even if the title was cleared.
    var shownTitle: String {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "Untitled pattern" : name
    }
    var isPDF: Bool { filename.lowercased().hasSuffix(".pdf") }
}

struct YarnEntry: Identifiable, Codable, Equatable {
    var id = UUID()
    var name = ""
    var brand = ""
    var colourway = ""
    var dyeLot = ""
    var fibre = ""
    var weight = ""
    var skeins = 1.0
    var gramsPerSkein = 50.0
    var metresPerSkein = 0.0
    var location = ""
    var notes = ""
    var photoFilename: String? = nil
    var projectID: UUID? = nil
    var gramsRemaining: Double { skeins * gramsPerSkein }
}

struct UserPreferences: Codable, Equatable {
    var name = ""
    var sundayReminder = false
    var simpleLockScreenTimer = false
    var appearance: Appearance? = nil
}

extension UserPreferences {
    static func greeting(hour: Int, name: String?) -> String {
        let hello = "Good " + (hour < 12 ? "morning" : hour < 18 ? "afternoon" : "evening")
        let name = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? hello : "\(hello), \(name)"
    }
}

struct KnittingSession: Identifiable, Codable, Equatable {
    var id = UUID()
    var projectID: UUID
    var start: Date
    var end: Date
}

struct RowEvent: Identifiable, Codable, Equatable {
    var sectionID: UUID? = nil
    var id = UUID()
    var projectID: UUID
    var sourceID: UUID
    var date: Date
    var delta: Int
}

struct WeekSummary: Equatable {
    var start: Date
    var end: Date
    var seconds: TimeInterval = 0
    var rows = 0
    var days = 0
}

enum KnittingStatistics {
    /// Monday through Sunday, using local calendar boundaries (including DST).
    static func week(containing date: Date, calendar: Calendar = .current) -> DateInterval {
        var cal = calendar
        cal.firstWeekday = 2
        cal.minimumDaysInFirstWeek = 4
        return cal.dateInterval(of: .weekOfYear, for: date)!
    }
    static func summary(data: AppData, weekStart: Date, now: Date = Date(), calendar: Calendar = .current)
        -> WeekSummary
    {
        let interval = week(containing: weekStart, calendar: calendar)
        let cutoff = min(interval.end, now)
        var result = WeekSummary(start: interval.start, end: interval.end)
        var sessions = data.sessions ?? []
        for project in data.projects where project.clock.isRunning {
            if let start = project.statisticsSessionStart {
                sessions.append(KnittingSession(projectID: project.id, start: start, end: now))
            }
        }
        for session in sessions {
            result.seconds += max(0, min(session.end, cutoff).timeIntervalSince(max(session.start, interval.start)))
        }
        result.rows = max(
            0,
            (data.rowEvents ?? []).filter { $0.date >= interval.start && $0.date < interval.end && $0.date <= now }
                .reduce(0) { $0 + $1.delta })
        var date = interval.start
        let logged = Set(data.knittingDays ?? [])
        while date < interval.end && date <= now {
            if logged.contains(KnittingStreak.dayKey(date, calendar: calendar)) { result.days += 1 }
            guard let next = calendar.date(byAdding: .day, value: 1, to: date), next > date else { break }
            date = next
        }
        return result
    }
}

extension AppData {
    var allMediaFiles: [String] {
        var names = allProjects.flatMap(\.mediaFiles)
        for pattern in patterns ?? [] {
            if let image = pattern.imageFilename { names.append(image) }
            if !pattern.isPDF { names.append(pattern.filename) }
            names += (pattern.charts ?? []).compactMap(\.imageFilename)
        }
        return names + (yarns ?? []).compactMap(\.photoFilename)
    }
    var allPatternFiles: [String] {
        Array(Set(allProjects.compactMap { $0.pattern?.filename } + (patterns ?? []).filter(\.isPDF).map(\.filename)))
    }

    /// Called on the first load of v1/v2 data. Do not invent historical activity.
    mutating func migrateWorkspace(at now: Date = Date()) {
        if statisticsSince == nil {
            statisticsSince = now
            for i in projects.indices { projects[i].statisticsSessionStart = projects[i].clock.isRunning ? now : nil }
        }
        var saved = patterns ?? []
        for project in projects where schemaVersion < 3 {
            if let guide = project.pattern, !saved.contains(where: { $0.filename == guide.filename }) {
                saved.append(
                    SavedPattern(
                        title: guide.displayName, category: project.icon ?? .other, filename: guide.filename,
                        guide: guide))
            }
            for chart in project.charts ?? [] {
                if let filename = chart.imageFilename, !saved.contains(where: { $0.filename == filename }) {
                    saved.append(
                        SavedPattern(
                            title: chart.name, category: project.icon ?? .other, filename: filename,
                            imageFilename: filename))
                }
            }
        }
        patterns = saved
        for p in projects.indices {
            for c in projects[p].counters.indices where projects[p].counters[c].countsTowardStatistics == nil {
                projects[p].counters[c].countsTowardStatistics = c == 0
            }
        }
        schemaVersion = 3
    }

    /// Close the current session in the archive only. Never pause the user's timer.
    func backupSnapshot(at now: Date) throws -> AppData {
        var copy = self
        for i in copy.projects.indices { copy.projects[i].clock.pause(at: now) }
        copy.reconcileTimers(previous: self, at: now)
        try copy.validate()
        return copy
    }

    /// Record completed sessions whenever any screen stops, resets or switches a timer.
    mutating func reconcileTimers(previous: AppData, at now: Date = Date()) {
        for old in previous.projects where old.clock.isRunning {
            let next = projects.first { $0.id == old.id }
            if next?.clock.startedAt != old.clock.startedAt {
                if let start = old.statisticsSessionStart, now > start {
                    sessions = (sessions ?? []) + [KnittingSession(projectID: old.id, start: start, end: now)]
                }
            }
        }
        for i in projects.indices {
            let old = previous.projects.first { $0.id == projects[i].id }
            if !projects[i].clock.isRunning {
                projects[i].statisticsSessionStart = nil
            } else if old?.clock.startedAt != projects[i].clock.startedAt || projects[i].statisticsSessionStart == nil {
                projects[i].statisticsSessionStart = now
            }
        }
    }

    mutating func logRows(projectID: UUID, sourceID: UUID, delta: Int, at date: Date = Date(), sectionID: UUID? = nil) {
        guard delta != 0 else { return }
        // Attribute an undo to the original row, even after local midnight.
        if delta == -1,
            let last = rowEvents?.lastIndex(where: {
                $0.projectID == projectID && $0.sourceID == sourceID && $0.date <= date && ($0.sectionID == nil || $0.sectionID == sectionID)
            }), rowEvents?[last].delta == 1
        {
            rowEvents?.remove(at: last)
            return
        }
        if rowEvents == nil { rowEvents = [] }
        rowEvents?.append(RowEvent(sectionID: sectionID, projectID: projectID, sourceID: sourceID, date: date, delta: delta))
    }
}

/// Writes the usual save format, but re-encodes only the row history that changed since the last save.
/// Encoding every past row again on each tap grows slower with every year of knitting.
struct SaveEncoder {
    private static let blockSize = 256
    private var blocks: [(events: [RowEvent], json: Data)] = []

    mutating func encode(_ data: AppData) throws -> Data {
        let encoder = JSONEncoder()
        guard let events = data.rowEvents, !events.isEmpty else {
            blocks = []
            return try encoder.encode(data)
        }
        var rest = data
        rest.rowEvents = nil
        var json = try encoder.encode(rest)
        // Reopen the finished object, {…}, to add the history as its last field.
        guard json.last == UInt8(ascii: "}"), json.count > 2 else { return try encoder.encode(data) }
        json.removeLast()
        json.append(contentsOf: Data(",\"rowEvents\":[".utf8))
        var fresh: [(events: [RowEvent], json: Data)] = []
        for start in stride(from: 0, to: events.count, by: Self.blockSize) {
            let part = events[start..<min(events.count, start + Self.blockSize)]
            if blocks.indices.contains(fresh.count), blocks[fresh.count].events.elementsEqual(part) {
                fresh.append(blocks[fresh.count])
            } else {
                // Drop the brackets of the encoded array, so that blocks can be joined.
                let copy = Array(part)
                fresh.append((copy, Data(try encoder.encode(copy).dropFirst().dropLast())))
            }
            if start > 0 { json.append(UInt8(ascii: ",")) }
            json.append(fresh[fresh.count - 1].json)
        }
        json.append(contentsOf: Data("]}".utf8))
        blocks = fresh
        return json
    }
}

extension YarnEntry {
    /// "1 skein", "12.5 skeins" or "0.25 skeins".
    func skeinsText(locale: Locale = .current) -> String {
        let one = (skeins * 100).rounded() == 100
        return YarnWeighing.number(skeins, locale: locale) + (one ? " skein" : " skeins")
    }
    func colourCopy() -> YarnEntry {
        YarnEntry(name: name, brand: brand, fibre: fibre, weight: weight,
                  gramsPerSkein: gramsPerSkein, metresPerSkein: metresPerSkein)
    }
    static let starters = [
        YarnEntry(name:"Cumulus",brand:"Fyberspates",fibre:"74% baby Suri alpaca, 26% silk",weight:"Lace",gramsPerSkein:25,metresPerSkein:150),
        YarnEntry(name:"Soft Silk Mohair",brand:"Knitting for Olive",fibre:"70% mohair, 30% silk",weight:"Lace",gramsPerSkein:25,metresPerSkein:225)
    ]
    mutating func applySpecs(_ source: YarnEntry) {
        name = source.name
        brand = source.brand
        fibre = source.fibre
        weight = source.weight
        gramsPerSkein = source.gramsPerSkein
        metresPerSkein = source.metresPerSkein
    }
    var stockGrams: Double {
        get { gramsRemaining }
        set { if gramsPerSkein > 0 { skeins = newValue / gramsPerSkein } }
    }
    static func catalogue(_ stash: [YarnEntry]) -> [YarnEntry] {
        var seen = Set<String>()
        return (stash.reversed() + starters).filter {
            seen.insert(($0.brand.trimmingCharacters(in:.whitespaces)+"|"+$0.name.trimmingCharacters(in:.whitespaces)).lowercased()).inserted
        }.sorted { $0.brand + $0.name < $1.brand + $1.name }
    }
}

enum YarnLookup {
    typealias Row = [String:Any]
    static func parse(_ data: Data) throws -> [Row] {
        guard let root = try JSONSerialization.jsonObject(with:data) as? Row else { return [] }
        if let yarn = root["yarn"] as? Row { return [yarn] }
        if let map = root["yarns"] as? [String:Row] { return Array(map.values) }
        return root["yarns"] as? [Row] ?? []
    }
    static func entry(_ row: Row) -> YarnEntry {
        func string(_ v: Any?) -> String {
            if let s = v as? String { return s }
            if let n = v as? NSNumber { return n.stringValue }
            return (v as? Row)?["name"] as? String ?? ""
        }
        let blend = (row["yarn_fibers"] as? [Row] ?? []).compactMap { part -> String? in
            let pct = string(part["percentage"])
            let fiber = string(part["fiber_type"] ?? part["fiber"] ?? part["name"])
            return fiber.isEmpty ? nil : (pct.isEmpty ? "" : pct+"% ")+fiber
        }
        let metres = Double(string(row["meterage"] ?? row["meters"])) ?? ((Double(string(row["yardage"])) ?? 0)*0.9144).rounded()
        let company = string(row["yarn_company"])
        return YarnEntry(name:string(row["name"]),brand:company.isEmpty ? string(row["yarn_company_name"]) : company,
                         fibre:blend.isEmpty ? string(row["fiber_content"]) : blend.joined(separator:", "),
                         weight:string(row["yarn_weight"] ?? row["yarn_weight_name"]),
                         gramsPerSkein:Double(string(row["grams"])) ?? 0,metresPerSkein:metres)
    }
}

extension YarnLookup {
    static func pasted(_ text: String, base: YarnEntry) -> YarnEntry? {
        let lines = text.components(separatedBy:.newlines).map { $0.trimmingCharacters(in:.whitespaces) }.filter { !$0.isEmpty }
        let raw = lines.joined(separator:" ")
        func first(_ pattern: String) -> String? {
            guard let range = raw.range(of:pattern,options:[.regularExpression,.caseInsensitive]) else { return nil }
            return String(raw[range])
        }
        func number(_ unit:String) -> Double? {
            guard let match = first(#"(?<![0-9.,])[0-9]+(?:[.,][0-9]+)*\s*(?:"# + unit + #")\b"#) else { return nil }
            // Ravelry writes "1,312 yards", whatever language the phone uses.
            return YarnWeighing.amount(
                from: String(match.prefix { $0.isNumber || $0 == "." || $0 == "," }), locale: Locale(identifier: "en_US"))
        }
        var yarn = base
        var found = false
        if let g = number("g|grams?") { yarn.gramsPerSkein=g;found=true }
        if let m = number("m|meters?|metres?") { yarn.metresPerSkein=m;found=true }
        else if let yd = number("yards?|yds?") { yarn.metresPerSkein=(yd*0.9144).rounded();found=true }
        if let w = first(#"(?<=weight )(?:(?:light|heavy|super) )?(?:lace|fingering|sport|dk|worsted|aran|bulky|chunky|jumbo|cobweb)\b"#) {
            yarn.weight=w;found=true
        }
        let fibres = lines.filter { $0.range(of:#"^\d{1,3}(?:\.\d+)?\s*%\s*\p{L}"#,options:.regularExpression) != nil }
        if !fibres.isEmpty { yarn.fibre=fibres.joined(separator:", ");found=true }
        return found ? yarn : nil
    }
}
