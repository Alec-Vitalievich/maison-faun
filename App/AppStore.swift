import Combine
import Foundation
import PDFKit

@MainActor
final class AppStore: ObservableObject {
    static let shared = AppStore()
    @Published private(set) var data = AppData() {
        didSet {
            let look = data.preferences?.appearance
            if look != oldValue.preferences?.appearance { Look.use(look) }
        }
    }
    @Published var errorMessage: String?
    /// A page covers the whole screen and shows its own notices.
    @Published var fullScreenOpen = false
    private var loadFailed = false
    private var saveEncoder = SaveEncoder()
    private static let largestBackup = 300_000_000
    /// iOS gives an app little time and memory once it’s closed.
    private static let largestAutomaticBackup = 120_000_000

    static var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PurlBloom", isDirectory: true)
    }
    static var patternsDirectory: URL { directory.appendingPathComponent("Patterns", isDirectory: true) }
    static var mediaDirectory: URL { directory.appendingPathComponent("Media", isDirectory: true) }
    static var homePhotoURL: URL { URL.applicationSupportDirectory.appendingPathComponent("home-banner.jpg") }
    static let homePhotoKey = "homeBannerRevision"
    static let storyLayoutKeys = ["story.project.style.v1", "story.progress.style.v1"]
    private static var stateURL: URL { directory.appendingPathComponent("projects.json") }

    private init() {
        do {
            try Self.prepareDirectories()
            if FileManager.default.fileExists(atPath: Self.stateURL.path) {
                var loaded = try JSONDecoder().decode(AppData.self, from: Data(contentsOf: Self.stateURL))
                try loaded.validate()
                loaded.migrateWorkspace()
                for i in loaded.projects.indices {
                    loaded.projects[i].openGuide()
                }
                try loaded.validate()
                try JSONEncoder().encode(loaded).write(
                    to: Self.stateURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                data = loaded
            }
        } catch {
            loadFailed = true
            errorMessage =
                "Your saved data could not be opened. It has been left untouched. Try reopening after unlocking the phone, or restore a backup. \(error.localizedDescription)"
        }
    }

    static func prepareDirectories() throws {
        for url in [directory, patternsDirectory, mediaDirectory] {
            try FileManager.default.createDirectory(
                at: url, withIntermediateDirectories: true,
                attributes: [
                    .protectionKey: FileProtectionType.completeUntilFirstUserAuthentication
                ])
        }
    }

    func project(_ id: UUID) -> KnittingProject? { data.projects.first { $0.id == id } }

    private func commit(
        _ candidate: AppData, allowRecovery: Bool = false, reconcile: Bool = true, at instant: Date = Date()
    ) throws {
        var candidate = candidate
        candidate.schemaVersion = 3
        if candidate.statisticsSince == nil { candidate.migrateWorkspace() }
        for i in candidate.projects.indices where !allowRecovery {
            let current = candidate.projects[i]
            let old = project(current.id)
            if let old, old == current { continue }
            let moved = old?.pattern?.active?.id != current.pattern?.active?.id
            let changed = moved
                || old?.guideCounter?.id != current.guideCounter?.id
                || old?.linkRowsToGuide != current.linkRowsToGuide
            candidate.projects[i].alignGuide(select: changed, newSection: moved && old?.pattern != nil)
        }
        if reconcile {
            candidate.reconcileTimers(previous: data, at: instant)
            candidate.noteCountResets(previous: data)
        }
        guard !loadFailed || allowRecovery else {
            throw PurlError.message("Saved data could not be loaded. Restore a backup before making changes.")
        }
        try candidate.validate()
        try Self.prepareDirectories()
        let encoded = try saveEncoder.encode(candidate)
        // Write first. Publish only after success, so a failed save never looks saved.
        try encoded.write(to: Self.stateURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        data = candidate
        loadFailed = false
        LiveActivityController.shared.scheduleRefresh()
    }

    @discardableResult
    func addProject(name: String, counterCount: Int = 2, icon: ProjectIcon = .sweater) throws -> UUID {
        var candidate = data
        var project = KnittingProject(name: String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200)))
        project.icon = icon
        project.counters = (0..<max(0, counterCount)).map { index in
            RowCounter(
                name: index == 0 ? "Rows" : index == 1 ? "Pattern repeats" : "Counter \(index + 1)",
                countsTowardStatistics: index == 0)
        }
        project.selectedCounterID = project.counters.first?.id
        candidate.projects.append(project)
        try commit(candidate)
        return project.id
    }

    func changeProject(_ id: UUID, _ change: (inout KnittingProject) -> Void) throws {
        var candidate = data
        guard let index = candidate.projects.firstIndex(where: { $0.id == id }) else {
            throw PurlError.message("This project no longer exists.")
        }
        change(&candidate.projects[index])
        try commit(candidate)
    }

    func deleteProject(_ id: UUID) throws {
        try changeData { $0.putAside(id) }
    }

    func resolveDeleted(_ id: UUID, restore: Bool) throws {
        guard let item = data.deletedProjects?.first(where: { $0.id == id }) else { return }
        try changeData { candidate in
            candidate.deletedProjects?.removeAll { $0.id == id }
            if restore { candidate.projects.append(item) }
            else {
                for i in candidate.yarns?.indices ?? 0..<0 where candidate.yarns?[i].projectID == id {
                    candidate.yarns?[i].projectID = nil
                }
            }
        }
        if !restore {
            removeUnusedMedia(item.mediaFiles)
            if let filename = item.pattern?.filename { removeUnusedPatterns([filename]) }
        }
    }

    func count(projectID: UUID, counterID: UUID, delta: Int) throws {
        var candidate = data
        try candidate.countFromControl(projectID: projectID, counterID: counterID, delta: delta)
        try commit(candidate)
    }

    func setTimer(projectID: UUID, running: Bool) throws {
        var candidate = data
        guard let index = candidate.projects.firstIndex(where: { $0.id == projectID }) else {
            throw PurlError.message("Project not found.")
        }
        let now = Date()
        if running {
            try candidate.projects[index].requireActive()
            candidate.recordKnitting(at: now)
            // One person can knit one project at a time. Preserve other totals.
            for i in candidate.projects.indices where i != index { candidate.projects[i].clock.pause(at: now) }
            candidate.projects[index].onHold = false
            candidate.projects[index].clock.resume(at: now)
        } else {
            candidate.projects[index].clock.pause(at: now)
        }
        candidate.projects[index].recentUse = now
        try commit(candidate, at: now)
    }

    func report(_ operation: () throws -> Void) {
        do { try operation() } catch { errorMessage = error.localizedDescription }
    }

    func markKnittedToday() throws {
        var candidate = data
        candidate.recordKnitting()
        try commit(candidate)
    }

    func dismissReminders(ids: Set<UUID>) throws {
        var candidate = data
        candidate.pendingReminders?.removeAll { ids.contains($0.id) }
        try commit(candidate)
    }

    func changeChart(
        projectID: UUID, chartID: UUID, knitting: Bool = false, undoRow: Bool = false,
        _ change: (inout KnittingChart) -> Void
    ) throws {
        var candidate = data
        guard let p = candidate.projects.firstIndex(where: { $0.id == projectID }),
            let c = candidate.projects[p].charts?.firstIndex(where: { $0.id == chartID })
        else { throw PurlError.message("Chart not found.") }
        if knitting || undoRow { try candidate.projects[p].requireActive() }
        let before = candidate.projects[p].charts![c]
        change(&candidate.projects[p].charts![c])
        let after = candidate.projects[p].charts![c]
        if knitting, before.countsTowardStatistics == true,
            after.currentRow != before.currentRow || after.repeatNumber != before.repeatNumber
                || (!before.finished && after.finished)
        {
            candidate.logRows(projectID: projectID, sourceID: chartID, delta: 1)
        }
        if knitting {
            candidate.recordKnitting()
            candidate.projects[p].recentUse = Date()
        }
        if undoRow && before.countsTowardStatistics == true
            && (before.finished && !after.finished || after.repeatNumber < before.repeatNumber
                || (after.repeatNumber == before.repeatNumber && after.currentRow == before.currentRow - 1))
            && before.cells == after.cells && before.crop == after.crop
        {
            candidate.logRows(projectID: projectID, sourceID: chartID, delta: -1)
        }
        try commit(candidate)
    }

    /// Backups made before 2.9 have no Home photo or story layouts, so yours stay as they are.
    private func restoreLooks(_ archive: PurlBackup) {
        let settings = UserDefaults.standard
        if let photo = archive.homePhoto, let jpeg = try? MediaFiles.savedJPEG(photo),
            (try? jpeg.write(to: Self.homePhotoURL, options: .atomic)) != nil
        {
            settings.set(UUID().uuidString, forKey: Self.homePhotoKey)
        }
        for key in Self.storyLayoutKeys {
            if let layout = archive.storyLayouts?[key], (try? JSONDecoder().decode(StoryDesign.self, from: layout)) != nil {
                settings.set(layout, forKey: key)
            }
        }
    }

    /// A picture from a backup is already in the app's own format, so it is kept exactly as it was.
    func saveImage(_ bytes: Data, asSaved: Bool = false) throws -> String {
        let jpeg = try asSaved ? MediaFiles.savedJPEG(bytes) : MediaFiles.normalizedJPEG(bytes)
        try Self.prepareDirectories()
        let name = UUID().uuidString + ".jpg"
        try jpeg.write(
            to: Self.mediaDirectory.appendingPathComponent(name),
            options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        return name
    }

    func removeUnusedMedia(_ names: [String]) {
        let used = Set(data.allMediaFiles)
        for name in names where !used.contains(name) && AppData.safeMediaName(name) {
            try? FileManager.default.removeItem(at: Self.mediaDirectory.appendingPathComponent(name))
        }
    }

    func setCover(projectID: UUID, bytes: Data?) throws {
        let old = project(projectID)?.coverFilename
        let name = try bytes.map { try saveImage($0) }
        do { try changeProject(projectID) { $0.coverFilename = name; $0.framing = nil } } catch {
            if let name { removeUnusedMedia([name]) }
            throw error
        }
        if let old { removeUnusedMedia([old]) }
    }

    func changeData(_ change: (inout AppData) throws -> Void) throws {
        var candidate = data
        try change(&candidate)
        try commit(candidate)
    }

    func removeUnusedPatterns(_ names: [String]) {
        let used = Set(data.allPatternFiles)
        for name in names where !used.contains(name) && AppData.safePatternName(name) {
            try? FileManager.default.removeItem(at: Self.patternsDirectory.appendingPathComponent(name))
        }
    }

    func saveYarn(_ yarn: YarnEntry) throws {
        try changeData { candidate in
            if let i = candidate.yarns?.firstIndex(where: { $0.id == yarn.id }) {
                candidate.yarns?[i] = yarn
            } else {
                candidate.yarns = (candidate.yarns ?? []) + [yarn]
            }
        }
    }

    /// There is something to lose, and it could be read.
    var worthBackingUp: Bool {
        !loadFailed && (!data.allProjects.isEmpty || data.patterns?.isEmpty == false || data.yarns?.isEmpty == false)
    }

    func makeBackup() throws -> Data { try backupMaker()() }

    /// Automatic backups keep only the last few copies, so an older one that still has the lost file is soon replaced.
    /// Says so once for each new loss.
    func warnAboutMissingFiles() {
        let key = "missingFilesSeen", settings = UserDefaults.standard
        let missing = missingFiles, seen = settings.integer(forKey: key)
        settings.set(missing, forKey: key)
        guard missing > seen, AutoBackup.shared.log.isOn, errorMessage == nil else { return }
        errorMessage =
            "\(counted(missing, "photo or PDF", many: "photos or PDFs")) couldn’t be found on this phone, so new backups are saved without \(missing == 1 ? "it" : "them"). If you need \(missing == 1 ? "it" : "them"), copy your oldest backup somewhere safe before it is replaced."
    }

    /// Photos and PDFs the app still lists but that are no longer on the phone.
    var missingFiles: Int {
        let files = Set(data.allPatternFiles).map { Self.patternsDirectory.appendingPathComponent($0) }
            + Set(data.allMediaFiles).map { Self.mediaDirectory.appendingPathComponent($0) }
        return files.filter(Self.isLost).count
    }

    /// Gone, empty, or a PDF that no longer starts like one. A file that can’t be opened just now isn’t called lost.
    private nonisolated static func isLost(_ url: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: url.path) else { return true }
        guard let file = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? file.close() }
        guard let start = try? file.read(upToCount: 5) else { return ((try? file.seekToEnd()) ?? 1) == 0 }
        return start.isEmpty || url.pathExtension.lowercased() == "pdf" && start != Data("%PDF-".utf8)
    }

    /// Takes a snapshot straight away. The returned work reads the PDFs and photos, so it can run in the background.
    func backupMaker(automatic: Bool = false) throws -> @Sendable () throws -> Data {
        guard !loadFailed else {
            throw PurlError.message("Saved data could not be read. Do not overwrite your previous backup.")
        }
        let kept = try data.backupSnapshot(at: Date())
        let patterns = Self.patternsDirectory, photos = Self.mediaDirectory
        let settings = UserDefaults.standard
        let homePhoto = (settings.string(forKey: Self.homePhotoKey) ?? "").isEmpty ? nil : Self.homePhotoURL
        let layouts = Dictionary(uniqueKeysWithValues: Self.storyLayoutKeys.compactMap { key in settings.data(forKey: key).map { (key, $0) } })
        let largest = Self.largestBackup, largestAutomatic = Self.largestAutomaticBackup
        return {
            let pdfFiles = Set(kept.allPatternFiles), mediaFiles = Set(kept.allMediaFiles)
            if automatic {
                let files = pdfFiles.map { patterns.appendingPathComponent($0) }
                    + mediaFiles.map { photos.appendingPathComponent($0) }
                let size = files.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) }
                guard size < largestAutomatic else {
                    throw PurlError.message(
                        "Your patterns and photos are now too large to back up automatically. Use Export backup in Projects instead."
                    )
                }
            }
            var pdfs: [String: Data] = [:]
            var media: [String: Data] = [:]
            var missing: [String] = []
            // One lost photo must not stop everything else from being saved. A file that is there has to be readable.
            func read(_ url: URL) throws -> Data? {
                if !Self.isLost(url) { return try Data(contentsOf: url) }
                missing.append(url.lastPathComponent)
                return nil
            }
            for name in pdfFiles { pdfs[name] = try read(patterns.appendingPathComponent(name)) }
            for name in mediaFiles { media[name] = try read(photos.appendingPathComponent(name)) }
            var backup = PurlBackup(data: kept, pdfs: pdfs, media: media)
            backup.missing = missing.isEmpty ? nil : missing.sorted()
            backup.homePhoto = homePhoto.flatMap { try? Data(contentsOf: $0) }
            backup.storyLayouts = layouts.isEmpty ? nil : layouts
            try backup.validateFiles()
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let bytes = try encoder.encode(backup)
            guard bytes.count < largest else {
                throw PurlError.message(
                    "This backup would be too large to restore. Remove some patterns or photos you no longer need, then export again."
                )
            }
            return bytes
        }
    }

    func restore(_ bytes: Data) throws {
        guard bytes.count < Self.largestBackup else {
            throw PurlError.message("That backup is too large to restore on this device.")
        }
        guard var archive = try? JSONDecoder().decode(PurlBackup.self, from: bytes) else {
            throw PurlError.message(
                "This file isn’t a Maison Faun backup, or part of it is missing. Your projects haven’t been changed.")
        }
        try archive.prepareForRestore()
        try Self.prepareDirectories()
        var created: [URL] = []
        do {
            var images: [String: String] = [:]
            var pdfs: [String: String] = [:]
            // Already gone when the backup was made, so there is nothing to bring back.
            let missing = Set(archive.missing ?? [])
            for oldName in Set(archive.data.allMediaFiles) {
                guard let bytes = archive.media?[oldName] else {
                    if missing.contains(oldName) {
                        images[oldName] = UUID().uuidString + ".jpg"
                        continue
                    }
                    throw PurlError.message("An image is missing from this backup.")
                }
                let name = try saveImage(bytes, asSaved: true)
                created.append(Self.mediaDirectory.appendingPathComponent(name))
                images[oldName] = name
            }
            for oldName in archive.data.allPatternFiles {
                if archive.pdfs[oldName] == nil, missing.contains(oldName) {
                    pdfs[oldName] = UUID().uuidString + ".pdf"
                    continue
                }
                guard let bytes = archive.pdfs[oldName], bytes.starts(with: Data("%PDF-".utf8)) else {
                    throw PurlError.message("A PDF is missing or invalid in this backup.")
                }
                let name = UUID().uuidString + ".pdf"
                let url = Self.patternsDirectory.appendingPathComponent(name)
                try bytes.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                created.append(url)
                pdfs[oldName] = name
            }
            let liveCount = archive.data.projects.count
            archive.data.projects = archive.data.allProjects
            for i in archive.data.projects.indices {
                if let name = archive.data.projects[i].coverFilename {
                    archive.data.projects[i].coverFilename = images[name]
                }
                for c in archive.data.projects[i].charts?.indices ?? 0..<0 {
                    if let name = archive.data.projects[i].charts?[c].imageFilename {
                        archive.data.projects[i].charts?[c].imageFilename = images[name]
                    }
                }
                if let name = archive.data.projects[i].pattern?.filename {
                    archive.data.projects[i].pattern?.filename = pdfs[name]!
                }
            }
            archive.data.deletedProjects = Array(archive.data.projects.dropFirst(liveCount))
            archive.data.projects.removeLast(archive.data.projects.count - liveCount)
            for i in archive.data.patterns?.indices ?? 0..<0 {
                let old = archive.data.patterns![i]
                archive.data.patterns?[i].filename = (old.isPDF ? pdfs[old.filename] : images[old.filename])!
                if let image = old.imageFilename { archive.data.patterns?[i].imageFilename = images[image] }
                for c in old.charts?.indices ?? 0..<0 {
                    if let name = old.charts?[c].imageFilename { archive.data.patterns?[i].charts?[c].imageFilename = images[name] }
                }
                if old.guide != nil {
                    archive.data.patterns?[i].guide?.filename = (old.isPDF ? pdfs[old.filename] : images[old.filename])!
                }
            }
            for i in archive.data.yarns?.indices ?? 0..<0 {
                if let name = archive.data.yarns?[i].photoFilename {
                    archive.data.yarns?[i].photoFilename = images[name]
                }
            }
            if loadFailed, FileManager.default.fileExists(atPath: Self.stateURL.path) {
                try FileManager.default.copyItem(
                    at: Self.stateURL, to: Self.directory.appendingPathComponent("unreadable-\(UUID().uuidString).json")
                )
            }
            let oldFiles = data.allPatternFiles
            let oldMedia = data.allMediaFiles
            try commit(archive.data, allowRecovery: true, reconcile: false)
            removeUnusedMedia(oldMedia)
            removeUnusedPatterns(oldFiles)
            restoreLooks(archive)
        } catch {
            for url in created { try? FileManager.default.removeItem(at: url) }
            throw error
        }
    }
}
