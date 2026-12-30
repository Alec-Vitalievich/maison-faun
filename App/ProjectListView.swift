import SwiftUI
import UniformTypeIdentifiers

struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var bytes: Data
    init(bytes: Data) { self.bytes = bytes }
    init(configuration: ReadConfiguration) throws { bytes = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: bytes)
    }
}

@MainActor
struct ProjectListView: View {
    @EnvironmentObject private var store: AppStore
    @State private var addingProject = false
    @State private var exporting = false
    @State private var importing = false
    @State private var backup = BackupDocument(bytes: Data())
    @State private var pendingBackup: Data?
    @State private var confirmRestore = false
    @State private var erasing: KnittingProject?
    @State private var preview = ""
    @State private var automatic = false
    @State private var deleting: KnittingProject?

    @State private var search = ""
    @State private var status = "All"
    @State private var alphabetical = false
    @State private var appearance: KnittingProject?
    @State private var importingPattern = false
    @State private var created: UUID?
    @State private var openCreated = false
    private var filtered: [KnittingProject] {
        store.data.projects.filter { p in
            (search.isEmpty || p.name.localizedCaseInsensitiveContains(search))
                && (status == "All" || status == p.status || (status == "In progress" && p.clock.isRunning))
        }.sorted { a, b in
            alphabetical ? a.name.localizedStandardCompare(b.name) == .orderedAscending : a.lastUsed > b.lastUsed
        }
    }
    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                HStack {
                    Image(systemName: "magnifyingglass")
                    TextField("Search projects", text: $search)
                    Menu {
                        Picker("Show", selection: $status) {
                            ForEach(["All", "In progress", "On hold", "Finished"], id: \.self) { Text($0).tag($0) }
                        }
                        Toggle("Sort by name", isOn: $alphabetical)
                    } label: {
                        Image(
                            systemName: status == "All"
                                ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill"
                        ).font(.faun(27, relativeTo: .title2)).frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Filter and sort")
                }.padding(.horizontal, 14).background(PurlTheme.blush, in: Capsule())
                if status != "All" { Button("Showing \(status.lowercased())  ×") { status = "All" }.font(.faun(16, relativeTo: .footnote)) }
                if filtered.isEmpty {
                    FawnArt().frame(height: 155)
                    Text(store.data.projects.isEmpty ? "Your first project" : "No matching projects").balletHeading(31, relativeTo: .title2)
                    Button("New project", systemImage: "plus") { addingProject = true }.buttonStyle(
                        PurlPrimaryButtonStyle())
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 143), spacing: 12)], spacing: 16) {
                        ForEach(filtered) { project in
                            ProjectTile(project: project, photo: { appearance = project })
                                .contextMenu {
                                    Button("Cover & icon", systemImage: "camera") { appearance = project }
                                    let finished = project.review?.completedAt != nil
                                    Button(
                                        finished ? "Move to In Progress" : "Mark as Finished",
                                        systemImage: finished ? "arrow.uturn.backward" : "checkmark.circle"
                                    ) {
                                        store.report {
                                            try store.changeProject(project.id) { $0.setFinished(!finished) }
                                        }
                                    }
                                    if !project.clock.isRunning && !finished {
                                        Button(project.onHold == true ? "Resume project" : "Put on hold") {
                                            store.report {
                                                try store.changeProject(project.id) {
                                                    $0.onHold = !($0.onHold ?? false)
                                                }
                                            }
                                        }
                                    }
                                    Button("Delete project", systemImage: "trash", role: .destructive) {
                                        deleting = project
                                    }
                                }
                        }
                    }
                }
                Button {
                    created = nil
                    importingPattern = true
                } label: {
                    Label("Start from a PDF or photo", systemImage: "doc.viewfinder").frame(maxWidth: .infinity)
                }.buttonStyle(PurlPrimaryButtonStyle())
                Text("Press and hold a card for more options. Back up your projects from the ••• menu.").font(.faun(16, relativeTo: .footnote))
                    .foregroundStyle(.secondary)
            }.padding(16)
        }.background(PurlTheme.background)
            .sheet(item: $appearance) { ProjectAppearanceView(projectID: $0.id) }
            .sheet(isPresented: $importingPattern, onDismiss: { if created != nil { openCreated = true } }) {
                PatternSetup(projectID: nil) { created = $0 }
            }
            .navigationDestination(isPresented: $openCreated) { if let created { ProjectView(projectID: created) } }
            .navigationTitle("Projects")
            .scrollContentBackground(.hidden).background(PurlTheme.background)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        if let deleted = store.data.deletedProjects, !deleted.isEmpty {
                            Menu("Recently deleted (\(deleted.count))", systemImage: "trash") {
                                ForEach(deleted) { item in
                                    Menu(item.name) {
                                        Button("Restore") { store.report { try store.resolveDeleted(item.id, restore: true) } }
                                        Button("Erase permanently", role: .destructive) { erasing = item }
                                    }
                                }
                            }
                        }
                        Section("Backups") {
                        Button("Export backup", systemImage: "square.and.arrow.up") {
                            store.report {
                                backup = BackupDocument(bytes: try store.makeBackup())
                                exporting = true
                            }
                        }
                        Button("Restore backup", systemImage: "square.and.arrow.down") { importing = true }
                        Button("Automatic backups", systemImage: "folder.badge.plus") { automatic = true }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("Backups and recently deleted projects")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("New project", systemImage: "plus") { addingProject = true }
                }
            }
            .sheet(isPresented: $addingProject) { NewProjectView() }
            .alert("Permanently erase \(erasing?.name ?? "project")?", isPresented: Binding(get: { erasing != nil }, set: { if !$0 { erasing = nil } }), presenting: erasing) { item in
                Button("Erase", role: .destructive) { store.report { try store.resolveDeleted(item.id, restore: false) } }
                Button("Cancel", role: .cancel) {}
            }
            .sheet(isPresented: $automatic) { AutomaticBackupsView() }
            .fileExporter(
                isPresented: $exporting, document: backup, contentType: .json, defaultFilename: "Maison-Faun-backup"
            ) { result in
                switch result {
                case .failure(let error): store.errorMessage = error.localizedDescription
                case .success:
                    let missing = store.missingFiles
                    if missing > 0 {
                        store.errorMessage =
                            "Your backup is saved. \(counted(missing, "photo or PDF", many: "photos or PDFs")) couldn’t be found on this phone, so everything else was saved without \(missing == 1 ? "it" : "them")."
                    }
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                store.report {
                    let url = try result.get()
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                    guard size < 300_000_000 else { throw PurlError.message("This backup is too large.") }
                    let bytes = try Data(contentsOf: url)
                    var archive = try JSONDecoder().decode(PurlBackup.self, from: bytes)
                    try archive.prepareForRestore()
                    let names = archive.data.projects.prefix(3).map(\.name).joined(separator: ", ")
                    preview = "\(archive.data.projects.count) projects (\(names)), \(archive.data.deletedProjects?.count ?? 0) deleted, \(archive.pdfs.count) PDFs, \(archive.media?.count ?? 0) media files, \(archive.missing?.count ?? 0) missing."
                    pendingBackup = bytes
                    confirmRestore = true
                }
            }
            .confirmationDialog(
                "\(preview) Replace all projects with this backup? Export your current projects first if you want to keep them.",
                isPresented: $confirmRestore, titleVisibility: .visible
            ) {
                Button("Replace all projects", role: .destructive) {
                    guard let bytes = pendingBackup else { return }
                    store.report {
                        try store.restore(bytes)
                        Task { await store.repairCharts(again: true) }
                    }
                    pendingBackup = nil
                }
                Button("Cancel", role: .cancel) { pendingBackup = nil }
            }
            .confirmationDialog(
                "Move \(deleting?.name ?? "project") to Recently Deleted?",
                isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                titleVisibility: .visible
            ) {
                Button("Delete project", role: .destructive) {
                    if let id = deleting?.id { store.report { try store.deleteProject(id) } }
                    deleting = nil
                }
            }
    }
}

@MainActor
struct AutomaticBackupsView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    AutoBackupRows(small: .faun(17, relativeTo: .footnote))
                    let missing = store.missingFiles
                    if missing > 0 {
                        Text(
                            "\(counted(missing, "photo or PDF", many: "photos or PDFs")) couldn’t be found on this phone. Everything else is still backed up."
                        ).font(.faun(17, relativeTo: .footnote))
                    }
                } footer: {
                    Text(
                        "Pick a folder once, such as one in iCloud Drive. When you leave the app, your projects, patterns, photos and stash are saved there, up to twice a day. The last 3 copies are kept. Anyone who can open that folder can read them."
                    ).font(.faun(17, relativeTo: .footnote))
                }
            }
            .scrollContentBackground(.hidden).background(PurlTheme.background)
            .navigationTitle("Automatic backups").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

@MainActor
struct NewProjectView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var counterCount = 2
    @State private var icon = ProjectIcon.sweater

    var body: some View {
        NavigationStack {
            Form {
                Section("What are you making?") { TextField("e.g. Pink cardigan", text: $name) }
                Section("Choose an icon") { ProjectIconPicker(selection: $icon) }
                Section {
                    Stepper("Starting counters: \(counterCount)", value: $counterCount, in: 0...20)
                } footer: {
                    Text(
                        "You can add, rename or remove counters at any time. The first two start as Rows and Pattern repeats."
                    )
                }
            }.scrollContentBackground(.hidden).background(PurlTheme.background)
            .navigationTitle("New project").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        store.report {
                            try store.addProject(name: name, counterCount: counterCount, icon: icon)
                            dismiss()
                        }
                    }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

@MainActor
private struct ProjectTile: View {
    let project: KnittingProject
    let photo: () -> Void
    var body: some View {
        ZStack(alignment: .topTrailing) {
            NavigationLink(value: project.id) {
                VStack(alignment: .leading, spacing: 0) {
                    Color.clear.aspectRatio(1.08, contentMode: .fit)
                        .overlay {
                            if let filename = project.coverFilename {
                                SavedPhoto(filename: filename, framing: project.framing)
                            } else {
                                ZStack {
                                    LinearGradient(
                                        colors: [PurlTheme.babyPink.opacity(0.7), PurlTheme.background],
                                        startPoint: .topLeading, endPoint: .bottomTrailing)
                                    RoundedRectangle(cornerRadius: 14).inset(by: 9).stroke(
                                        PurlTheme.thread.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                                    ProjectIconView(icon: project.icon ?? .sweater).padding(32)
                                }
                            }
                        }.clipped()
                        .overlay(alignment: .bottomLeading) {
                            Text(project.status).font(.faunBold(14, relativeTo: .caption2)).padding(.horizontal, 10).padding(.vertical, 6)
                                .foregroundStyle(Color(chartHex: "582E40"))
                                .background(
                                    Color(
                                        chartHex: project.status == "Finished"
                                            ? "D8EADC" : project.status == "On hold" ? "E5DEEF" : "FCDDE6"),
                                    in: Capsule()
                                ).padding(9)
                        }
                    VStack(alignment: .leading, spacing: 6) {
                        Text(project.name).balletHeading(26, relativeTo: .headline).lineLimit(3).minimumScaleFactor(0.75)
                            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                        HStack(spacing: 2) {
                            Text(project.lastUsed, style: .relative)
                            Text("ago")
                        }.font(.faun(15, relativeTo: .caption)).foregroundStyle(.secondary).lineLimit(1)
                        TimelineView(.periodic(from: .now, by: 30)) { context in
                            Text(
                                ActivityReport.duration(project.clock.elapsed(at: context.date)) + "  ·  "
                                    + (project.guideRow.map { "Row \($0)" } ?? counted(project.rowCounter?.value ?? 0, "row"))
                            ).font(.faunBold(15, relativeTo: .caption)).lineLimit(1)
                        }
                        ProgressView(value: project.completion ?? 0).tint(PurlTheme.thread).opacity(
                            project.completion == nil ? 0 : 1
                        ).accessibilityLabel("Project progress").accessibilityHidden(project.completion == nil)
                    }.padding(12)
                }.background(PurlTheme.blush).clipShape(RoundedRectangle(cornerRadius: 20))
                    .overlay(RoundedRectangle(cornerRadius: 20).stroke(PurlTheme.thread.opacity(0.24), lineWidth: 1))
            }.buttonStyle(.plain)
            Button(action: photo) {
                Image(systemName: "camera.fill").font(.faun(18, relativeTo: .subheadline)).frame(width: 33, height: 33)
                    .background(PurlTheme.blush, in: Circle()).frame(width: 48, height: 48)
            }.accessibilityLabel("Choose cover for \(project.name)")
        }
    }
}
