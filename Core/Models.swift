import Foundation

struct RowCounter: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var value: Int = 0
    var goal: Int? = nil
    var rowNotes: [RowNote]? = nil
    var countsTowardStatistics: Bool? = nil
    var lastTap: CounterTap? = nil

    mutating func increment(by delta: Int) {
        value = min(999_999, max(0, value + delta))
    }
}

/// Optional on old counters so upgrading never invents a previous tap.
struct CounterTap: Codable, Equatable {
    var date: Date
    var delta: Int

    func label(at now: Date) -> String {
        let seconds = max(0, now.timeIntervalSince(date))
        let minutes = Int(min(seconds.isFinite ? seconds : 0, 315_576_000) / 60)
        let age = minutes == 0 ? "just now" : "\(minutes) minute\(minutes == 1 ? "" : "s") ago"
        return "Last tapped \(delta > 0 ? "+" : "−") · \(age)"
    }
}

struct KnittingClock: Codable, Equatable {
    var accumulated: TimeInterval = 0
    var startedAt: Date? = nil
    var isRunning: Bool { startedAt != nil }

    func elapsed(at now: Date = Date()) -> TimeInterval {
        accumulated + (startedAt.map { max(0, now.timeIntervalSince($0)) } ?? 0)
    }

    mutating func resume(at now: Date = Date()) {
        guard startedAt == nil else { return }
        startedAt = now
    }

    mutating func pause(at now: Date = Date()) {
        accumulated = elapsed(at: now)
        startedAt = nil
    }

    mutating func reset() {
        accumulated = 0
        startedAt = nil
    }

    static func formatted(_ seconds: TimeInterval) -> String {
        let whole = Int(max(0, min(seconds.isFinite ? seconds : 0, 315_576_000)))
        return String(format: "%02d:%02d:%02d", whole / 3600, (whole / 60) % 60, whole % 60)
    }
}

struct PatternPage: Codable, Equatable {
    var number: Int
    var text: String
    var usedOCR: Bool
}

struct GuideStep: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var instruction: String
    var pageNumber: Int
    var isComplete = false
    var sourcePages: [Int]? = nil
    var chartID: UUID? = nil
    var chartPasses: Int? = nil
    var rowsWorked: Int? = nil
    var sectionCounterID: UUID? = nil
    var checkpoint: Int? = nil
    var rowGoal: Int? = nil
    var castOn: CastOn? = nil
    var lastWorkedAt: Date? = nil
    var rowRepeat: RowRepeat? = nil
    /// Repeats until you finish it, for "until the piece measures 30 cm".
    var openEnded: Bool? = nil
}

struct PatternGuide: Codable, Equatable {
    var filename: String
    var displayName: String
    var pages: [PatternPage]
    var steps: [GuideStep]
    var warnings: [String]
    var sizeNote = ""
    var sizing: PatternSizing? = nil
    var reviewed = false
    var referenceText: String? = nil
    var builderVersion: Int? = nil
    var pageInk: [Int: Data]? = nil
    var previousSteps: [GuideStep]? = nil
    var activeStepID: UUID? = nil
}

struct KnittingProject: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var createdAt = Date()
    var counters: [RowCounter] = [RowCounter(name: "Rows"), RowCounter(name: "Pattern repeats")]
    var selectedCounterID: UUID? = nil
    var clock = KnittingClock()
    var notes = ""
    var pattern: PatternGuide? = nil
    var icon: ProjectIcon? = nil
    var coverFilename: String? = nil
    var framing: CoverFraming? = nil
    var charts: [KnittingChart]? = nil
    var review: ProjectReview? = nil
    var statisticsSessionStart: Date? = nil
    var castOn: CastOn? = nil
    var onHold: Bool? = nil
    var recentUse: Date? = nil
    var linkRowsToGuide: Bool? = nil
    var weighings: [YarnWeighing]? = nil
    var gauge: KnittingGauge? = nil

    var mediaFiles: [String] {
        ([coverFilename] + (charts ?? []).map(\.imageFilename)).compactMap { $0 }
    }

    var selectedCounter: RowCounter? {
        counters.first { $0.id == selectedCounterID } ?? counters.first
    }

    mutating func selectNextCounter() {
        guard !counters.isEmpty else {
            selectedCounterID = nil
            return
        }
        let index = counters.firstIndex { $0.id == selectedCounter?.id } ?? 0
        chooseCounter(counters[(index + 1) % counters.count].id)
    }
}

struct AppData: Codable, Equatable {
    var schemaVersion = 3
    var projects: [KnittingProject] = []
    var deletedProjects: [KnittingProject]? = nil
    var allProjects: [KnittingProject] { projects + (deletedProjects ?? []) }
    var knittingDays: [String]? = nil
    var pendingReminders: [RowReminder]? = nil
    var patterns: [SavedPattern]? = nil
    var yarns: [YarnEntry]? = nil
    /// Yarns removed from the stash, kept so they can be chosen again.
    var yarnHistory: [YarnEntry]? = nil
    var preferences: UserPreferences? = nil
    var sessions: [KnittingSession]? = nil
    var rowEvents: [RowEvent]? = nil
    var statisticsSince: Date? = nil

    mutating func recordKnitting(at date: Date = Date(), calendar: Calendar = .current) {
        let day = KnittingStreak.dayKey(date, calendar: calendar)
        if !(knittingDays ?? []).contains(day) { knittingDays = (knittingDays ?? []) + [day] }
    }

    mutating func applyCounterChange(
        projectID: UUID, counterID: UUID, delta: Int, now: Date = Date(), sectionID: UUID? = nil, calendar: Calendar = .current
    ) throws {
        guard [-1, 1].contains(delta),
            let p = projects.firstIndex(where: { $0.id == projectID }),
            let c = projects[p].counters.firstIndex(where: { $0.id == counterID })
        else {
            throw PurlError.message("That counter is unavailable. Open Maison Faun to select another counter.")
        }
        try projects[p].requireActive()
        let previous = projects[p].counters[c].value
        projects[p].counters[c].increment(by: delta)
        guard projects[p].counters[c].value != previous else { return }
        projects[p].counters[c].lastTap = CounterTap(date: now, delta: delta)
        if delta < 0 {
            pendingReminders?.removeAll {
                $0.projectID == projectID && $0.counterID == counterID && $0.row == previous
            }
        }
        let counter = projects[p].counters[c]
        if counter.countsTowardStatistics ?? (c == 0) {
            logRows(projectID: projectID, sourceID: counterID, delta: counter.value - previous, at: now, sectionID: sectionID)
        }
        if counter.value > previous {
            recordKnitting(at: now, calendar: calendar)
            pendingReminders =
                (pendingReminders ?? [])
                + (counter.rowNotes ?? []).filter { $0.matches(counter.value) }.map {
                    RowReminder(
                        projectID: projectID, counterID: counterID, counterName: counter.name, row: counter.value,
                        text: $0.text, createdAt: now)
                }
        }
    }

    func validate() throws {
        guard [1, 2, 3].contains(schemaVersion) else {
            throw PurlError.message("This was saved by a different version of Maison Faun. Update the app, then try again.")
        }
        guard Set(allProjects.map(\.id)).count == allProjects.count else {
            throw PurlError.message("Duplicate project IDs in backup.")
        }
        guard Set((sessions ?? []).map(\.id)).count == (sessions ?? []).count,
            Set((patterns ?? []).map(\.id)).count == (patterns ?? []).count,
            Set((yarns ?? []).map(\.id)).count == (yarns ?? []).count,
            allMediaFiles.allSatisfy(Self.safeMediaName),
            (sessions ?? []).allSatisfy({
                $0.start.timeIntervalSince1970.isFinite && $0.end.timeIntervalSince1970.isFinite && $0.end >= $0.start
            }),
            (rowEvents ?? []).allSatisfy({ [-1, 1].contains($0.delta) && $0.date.timeIntervalSince1970.isFinite }),
            ((yarns ?? []) + (yarnHistory ?? [])).allSatisfy({
                [$0.skeins, $0.gramsPerSkein, $0.metresPerSkein].allSatisfy {
                    $0.isFinite && (0...1_000_000).contains($0)
                }
            })
        else { throw PurlError.message("Invalid library, stash or activity history.") }
        for pattern in patterns ?? [] {
            guard pattern.isPDF ? Self.safePatternName(pattern.filename) : Self.safeMediaName(pattern.filename),
                pattern.guide.map({ $0.filename == pattern.filename }) ?? true
            else { throw PurlError.message("Invalid pattern library file.") }
            for chart in pattern.charts ?? [] { try chart.validate() }
            for step in pattern.guide?.steps ?? [] { try step.validateProgress() }
        }
        try preferences?.appearance?.validate()
        for project in allProjects {
            for filename in project.mediaFiles {
                guard Self.safeMediaName(filename) else {
                    throw PurlError.message("Invalid image filename in saved data.")
                }
            }
            guard Set((project.charts ?? []).map(\.id)).count == (project.charts ?? []).count else {
                throw PurlError.message("Duplicate chart IDs.")
            }
            for chart in project.charts ?? [] { try chart.validate() }
            for counter in project.counters {
                if let tap = counter.lastTap {
                    guard [-1, 1].contains(tap.delta), tap.date.timeIntervalSince1970.isFinite else {
                        throw PurlError.message("Invalid counter tap history.")
                    }
                }
                guard
                    (counter.rowNotes ?? []).allSatisfy({
                        (1...999_999).contains($0.row) && !$0.text.isEmpty
                            && ($0.repeatEvery.map { (1...999_999).contains($0) } ?? true)
                    })
                else { throw PurlError.message("Invalid row reminder.") }
            }
            if let review = project.review {
                guard (1...5).contains(review.rating), (1...5).contains(review.difficulty) else {
                    throw PurlError.message("Invalid project rating.")
                }
            }
            guard project.name.count <= 200, project.clock.accumulated.isFinite,
                project.clock.startedAt.map({ $0.timeIntervalSince1970.isFinite }) ?? true,
                (0...315_576_000).contains(project.clock.accumulated),
                project.counters.allSatisfy({
                    (0...999_999).contains($0.value) && $0.name.count <= 200
                        && ($0.goal.map { (1...999_999).contains($0) } ?? true)
                }),
                Set(project.counters.map(\.id)).count == project.counters.count
            else {
                throw PurlError.message("The saved project contains invalid counters or timing data.")
            }
            try project.castOn?.validate()
            try project.validateWeighings()
            guard project.gauge?.isValid ?? true else { throw PurlError.message("Check the project’s gauge.") }
            if let guide = project.pattern {
                for step in guide.steps { try step.validateProgress() }
                guard guide.filename == URL(fileURLWithPath: guide.filename).lastPathComponent,
                    !guide.filename.contains(".."), guide.filename.lowercased().hasSuffix(".pdf"),
                    Set(guide.steps.map(\.id)).count == guide.steps.count
                else {
                    throw PurlError.message("The pattern backup is invalid.")
                }
            }
        }
    }

    static func safePatternName(_ name: String) -> Bool {
        name == URL(fileURLWithPath: name).lastPathComponent && !name.contains("..")
            && name.lowercased().hasSuffix(".pdf")
    }

    static func safeMediaName(_ name: String) -> Bool {
        name == URL(fileURLWithPath: name).lastPathComponent && !name.contains("..")
            && name.lowercased().hasSuffix(".jpg")
    }
}

struct PurlBackup: Codable {
    var format = "PurlBloom-3"
    var data: AppData
    var pdfs: [String: Data]
    var media: [String: Data]? = nil
    /// Photos and PDFs that were already gone when the backup was made.
    var missing: [String]? = nil
    var homePhoto: Data? = nil
    /// Saved story layouts, by the name each is kept under.
    var storyLayouts: [String: Data]? = nil

    /// Catch an incomplete file before replacing a working backup or writing any restored media.
    /// Files the backup itself lists as missing are fine: everything else still comes back.
    func validateFiles() throws {
        let gone = Set(missing ?? [])
        for name in data.allPatternFiles where !(pdfs[name] == nil && gone.contains(name)) {
            guard let bytes = pdfs[name], bytes.starts(with: Data("%PDF-".utf8)) else {
                throw PurlError.message("A pattern PDF is missing or damaged in this backup.")
            }
        }
        for name in Set(data.allMediaFiles) where !(media?[name] == nil && gone.contains(name)) {
            guard media?[name]?.isEmpty == false else {
                throw PurlError.message("An image is missing from this backup.")
            }
        }
    }

    mutating func prepareForRestore() throws {
        guard ["PurlBloom-1", "PurlBloom-2", "PurlBloom-3"].contains(format) else {
            throw PurlError.message("Choose a Maison Faun backup file. If it is one, update the app and try again.")
        }
        try data.validate()
        data.migrateWorkspace()
        try validateFiles()
        for i in data.deletedProjects?.indices ?? 0..<0 {
            data.deletedProjects?[i].clock.startedAt = nil
            data.deletedProjects?[i].statisticsSessionStart = nil
        }
        for i in data.projects.indices {
            data.projects[i].clock.startedAt = nil
            data.projects[i].statisticsSessionStart = nil
            // Reopen as on launch. Counter selection belongs to the saved project.
            data.projects[i].openGuide()
        }
        try data.validate()
    }
}

enum PurlError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self {
        case .message(let message): return message
        }
    }
}

struct CoverFraming: Codable, Equatable {
    var zoom = 1.0
    var x = 0.0
    var y = 0.0
}
