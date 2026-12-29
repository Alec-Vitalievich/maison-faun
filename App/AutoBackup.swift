import CryptoKit
import SwiftUI
import UniformTypeIdentifiers

/// Saves a copy of everything to a folder the person chose, when they leave the app.
/// This file is the same in Petal Study, Relevé, Cygne Élégant and Maison Faun.
@MainActor @Observable final class AutoBackup {
    struct Source {
        /// The start of each file’s name.
        var title: String
        /// The shortest time between copies.
        var every: TimeInterval = 3600
        var keep = 7
        /// Takes a snapshot straight away and returns the slower work, which runs in the background.
        var prepare: @MainActor () throws -> @Sendable () throws -> Data
    }
    enum Notice { case offer, trouble(String) }
    enum Trouble: LocalizedError {
        case folder
        var errorDescription: String? { "The backup folder can’t be found. It may have been moved or deleted. Choose a folder again." }
    }

    static let shared = AutoBackup()
    private static let key = "autoBackup"
    private(set) var log: BackupLog {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(log), forKey: Self.key) }
    }
    private(set) var working = false
    var notice: Notice?
    @ObservationIgnored private var source: Source?
    @ObservationIgnored private var picker: FolderPicker?
    @ObservationIgnored private var ticket = UIBackgroundTaskIdentifier.invalid

    private init() {
        log = UserDefaults.standard.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(BackupLog.self, from: $0) } ?? BackupLog()
    }
    func use(_ source: Source) { self.source = source }

    func leftApp() {
        guard let source, log.isDue(at: .now, every: source.every) else { return }
        run()
    }
    /// Offers backups once there is something worth keeping, and speaks up if they have stopped working.
    func opened(worthKeeping: Bool) async {
        #if DEBUG
        // UI tests of other screens shouldn’t be interrupted.
        if CommandLine.arguments.contains("-UITest") && !CommandLine.arguments.contains("-OfferBackup") { return }
        #endif
        try? await Task.sleep(for: .seconds(1.5))
        guard !Task.isCancelled, notice == nil, let top = Self.topPage(), top.presentingViewController == nil else { return }
        if log.shouldWarn(at: .now) {
            log.warned = .now
            notice = .trouble(log.problem ?? "")
        } else if worthKeeping && !log.isOn && !log.offered {
            log.offered = true
            notice = .offer
        }
    }
    func backUpNow() { run() }
    func turnOff() { log.turnOff() }

    func chooseFolder() {
        Task {
            // The alert or menu that asked has to close first.
            try? await Task.sleep(for: .seconds(0.6))
            guard let top = Self.topPage() else { return }
            let picker = FolderPicker { [weak self] url in
                self?.picker = nil
                if let url { self?.start(in: url) }
            }
            self.picker = picker
            top.present(picker.controller, animated: true)
        }
    }
    private func start(in folder: URL) {
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        do {
            log.use(folder: try folder.bookmarkData(), name: folder.lastPathComponent)
            run()
        } catch { notice = .trouble(error.localizedDescription) }
    }
    private static func topPage() -> UIViewController? {
        let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first(where: \.isKeyWindow)
        var page = window?.rootViewController
        while let next = page?.presentedViewController, !next.isBeingDismissed { page = next }
        return page
    }

    private func run() {
        guard !working, let source, let folder = log.folder else { return }
        let make: @Sendable () throws -> Data
        do { make = try source.prepare() } catch {
            log.failed(error.localizedDescription, at: .now)
            return
        }
        working = true
        let before = log, title = source.title, keep = source.keep
        // iOS allows a little time to finish after the app is left.
        ticket = UIApplication.shared.beginBackgroundTask { [weak self] in
            Task { @MainActor in self?.returnTicket() }
        }
        Task {
            let result = await Task.detached(priority: .utility) {
                Result { try Self.write(before, title, keep, make) }
            }.value
            working = false
            defer { if !working { returnTicket() } }
            // Nothing to record if the folder was changed or turned off in the meantime.
            if log.folder == folder {
                switch result {
                case .success(let updated): log = updated
                case .failure(let error): log.failed(error.localizedDescription, at: .now)
                }
            } else if log.isOn {
                returnTicket()
                run()
            }
        }
    }
    private func returnTicket() {
        guard ticket != .invalid else { return }
        UIApplication.shared.endBackgroundTask(ticket)
        ticket = .invalid
    }
    private nonisolated static func write(_ log: BackupLog, _ title: String, _ keep: Int, _ make: () throws -> Data) throws -> BackupLog {
        guard let bookmark = log.folder else { return log }
        var log = log, stale = false
        guard let folder = try? URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &stale) else { throw Trouble.folder }
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        let files = FileManager.default
        var isFolder: ObjCBool = false
        guard files.fileExists(atPath: folder.path, isDirectory: &isFolder), isFolder.boolValue,
              !folder.pathComponents.contains(".Trash") else { throw Trouble.folder }
        if stale, let fresh = try? folder.bookmarkData() { log.folder = fresh }
        log.folderName = folder.lastPathComponent

        func exists(_ name: String) -> Bool { files.fileExists(atPath: folder.appending(path: name).path) }
        let bytes = try make()
        let contents = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        let now = Date()
        if let last = log.copies.last, exists(last.name),
           contents == log.contents || Calendar.current.isDate(last.date, inSameDayAs: now) {
            var action = BackupLog.Action.create
            try coordinate(folder.appending(path: last.name), .forReplacing) { url in
                action = log.action(for: contents, onDisk: try digest(url), at: now)
                if action == .replace { try bytes.write(to: url, options: .atomic) }
            }
            switch action {
            case .unchanged: log.succeeded(at: now); return log
            case .replace: log.saved(last.name, contents: contents, at: now); return log
            case .create: break
            }
        }
        let name = log.newFileName(title, at: now, taken: exists)
        try coordinate(folder.appending(path: name), .forReplacing) { url in
            // A second device may have taken this name while we waited.
            guard !files.fileExists(atPath: url.path) else { throw CocoaError(.fileWriteFileExists) }
            try bytes.write(to: url, options: .atomic)
        }
        log.saved(name, contents: contents, at: now)
        for old in log.surplus(keeping: keep) {
            if let expected = old.contents, exists(old.name) {
                do {
                    try coordinate(folder.appending(path: old.name), .forDeleting) { url in
                        if try digest(url) == expected { try files.removeItem(at: url) }
                    }
                } catch { continue } // Retry later. Never delete a file we could not check.
            }
            log.copies.removeAll { $0 == old }
        }
        return log
    }

    /// Read in chunks. The snapshot itself may already be hundreds of megabytes.
    private nonisolated static func digest(_ url: URL) throws -> String? {
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true else { return nil }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var hash = SHA256()
        while let chunk = try file.read(upToCount: 256 * 1024), !chunk.isEmpty { hash.update(data: chunk) }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
    /// Lets iCloud Drive and other apps know about the change.
    private nonisolated static func coordinate(_ url: URL, _ options: NSFileCoordinator.WritingOptions, _ work: (URL) throws -> Void) throws {
        var problem: NSError?
        var result = Result<Void, Error>.failure(CocoaError(.fileWriteUnknown))
        NSFileCoordinator().coordinate(writingItemAt: url, options: options, error: &problem) { place in
            result = Result { try work(place) }
        }
        if let problem { throw problem }
        try result.get()
    }
}

private final class FolderPicker: NSObject, UIDocumentPickerDelegate {
    let controller = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
    private let done: (URL?) -> Void
    init(done: @escaping (URL?) -> Void) {
        self.done = done
        super.init()
        controller.delegate = self
    }
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { done(urls.first) }
    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { done(nil) }
}

/// Goes around the whole app.
struct AutoBackups: ViewModifier {
    var worthKeeping: Bool
    @Environment(\.scenePhase) private var phase
    private var backup: AutoBackup { .shared }
    func body(content: Content) -> some View {
        content
            .onChange(of: phase) { _, now in if now == .background { backup.leftApp() } }
            .task(id: phase) { if phase == .active { await backup.opened(worthKeeping: worthKeeping) } }
            .alert(title, isPresented: Binding(get: { backup.notice != nil }, set: { if !$0 { backup.notice = nil } }), presenting: backup.notice) { _ in
                Button("Choose a folder") { backup.chooseFolder() }
                Button("Not now", role: .cancel) {}
            } message: { notice in
                switch notice {
                case .offer: Text("Everything you’ve saved is only on this device. Pick a folder once, such as one in iCloud Drive, and a copy is kept there each day you use the app. You can also do this later where you save a backup.")
                case .trouble(let reason): Text(reason)
                }
            }
    }
    private var title: String {
        if case .trouble = backup.notice { return "Automatic backups have stopped" }
        return "Keep a backup?"
    }
}

/// The controls for a settings page. Each app adds its own background and heading.
struct AutoBackupRows: View {
    var small = Font.footnote
    private var backup: AutoBackup { .shared }
    var body: some View {
        let log = backup.log
        if log.isOn {
            VStack(alignment: .leading, spacing: 3) {
                Text("Saving to “\(place(log.folderName))”")
                Text(status(log)).font(small).opacity(0.75)
                if let problem = log.problem { Text(problem).font(small).fixedSize(horizontal: false, vertical: true) }
            }.accessibilityElement(children: .combine).accessibilityIdentifier("autoBackupStatus")
            Button("Back up now", systemImage: "arrow.clockwise") { backup.backUpNow() }.disabled(backup.working)
            Button("Change folder", systemImage: "folder") { backup.chooseFolder() }
            Button("Turn off automatic backups", systemImage: "xmark.circle") { backup.turnOff() }
        } else {
            Button("Turn on automatic backups", systemImage: "folder.badge.plus") { backup.chooseFolder() }.accessibilityIdentifier("autoBackup")
        }
    }
    /// The top level of iCloud Drive and of the device have names only iOS uses.
    private func place(_ folder: String) -> String {
        switch folder {
        case "com~apple~CloudDocs": return "iCloud Drive"
        case "File Provider Storage": return UIDevice.current.userInterfaceIdiom == .pad ? "On My iPad" : "On My iPhone"
        default: return folder
        }
    }
    private func status(_ log: BackupLog) -> String {
        if backup.working { return "Saving a copy…" }
        guard let last = log.copies.last else { return log.problem == nil ? "No copy yet" : "No copy could be saved" }
        let date = last.date.formatted(date: .abbreviated, time: .shortened)
        if log.problem != nil { return "The last copy is from \(date)" }
        return (log.checked ?? last.date) > last.date.addingTimeInterval(60) ? "Up to date. Last change saved \(date)" : "Last copy \(date)"
    }
}
