import PDFKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
extension AppStore {
    func importPatternFile(_ source: URL) throws -> SavedPattern {
        let access = source.startAccessingSecurityScopedResource()
        defer { if access { source.stopAccessingSecurityScopedResource() } }
        let size = try source.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= 40_000_000 else { throw PurlError.message("Choose a PDF under 30 MB or an image under 40 MB.") }
        let bytes = try Data(contentsOf: source)
        let title = source.deletingPathExtension().lastPathComponent
        if bytes.starts(with: Data("%PDF-".utf8)) {
            guard bytes.count <= 30_000_000, let pdf = PDFDocument(data: bytes), !pdf.isLocked,
                (1...100).contains(pdf.pageCount)
            else { throw PurlError.message("Use an unlocked PDF under 30 MB with 1–100 pages.") }
            if let saved = savedPattern(matching: bytes) { return saved }
            let pages = (0..<min(3, pdf.pageCount)).map {
                PatternPage(number: $0 + 1, text: pdf.page(at: $0)?.string ?? "", usedOCR: false)
            }
            let designer = PatternPlan.designer(pages, known: SavedPattern.designers(data.patterns ?? []))
            try Self.prepareDirectories()
            let filename = UUID().uuidString + ".pdf"
            let target = Self.patternsDirectory.appendingPathComponent(filename)
            try bytes.write(to: target, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            let pattern = SavedPattern(title: title, designer: designer, filename: filename)
            do { try changeData { $0.patterns = ($0.patterns ?? []) + [pattern] } } catch {
                try? FileManager.default.removeItem(at: target)
                throw error
            }
            return pattern
        }
        return try importPatternImage(bytes, title: title)
    }
    func importPatternImage(_ bytes: Data, title: String = "Image pattern") throws -> SavedPattern {
        let filename = try saveImage(bytes)
        let pattern = SavedPattern(title: title, filename: filename, imageFilename: filename)
        do { try changeData { $0.patterns = ($0.patterns ?? []) + [pattern] } } catch {
            removeUnusedMedia([filename])
            throw error
        }
        return pattern
    }
}

@MainActor
struct PatternLibraryView: View {
    @EnvironmentObject private var store: AppStore
    @State private var query = ""
    @State private var importing = false
    @State private var alphabetical = false
    @State private var category: ProjectIcon? = nil
    @State private var designer: String? = nil
    @State private var deleting: SavedPattern?
    private var patterns: [SavedPattern] {
        (store.data.patterns ?? []).filter { pattern in
            (query.isEmpty
                || "\(pattern.title) \(pattern.designer) \(pattern.notes)".localizedCaseInsensitiveContains(query))
                && (category == nil || pattern.category == category)
                && (designer.map { pattern.designer.localizedCaseInsensitiveContains($0) } ?? true)
        }.sorted {
            alphabetical
                ? $0.title.localizedStandardCompare($1.title) == .orderedAscending : $0.createdAt > $1.createdAt
        }
    }
    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if patterns.isEmpty {
                    ContentUnavailableView("Your pattern shelf", systemImage: "books.vertical",
                        description: Text("Keep PDFs and image patterns here, ready for your next project."))
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 143), spacing: 12)], spacing: 16) {
                    ForEach(patterns) { pattern in
                        NavigationLink {
                            PatternLibraryDetail(patternID: pattern.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 0) {
                                Color.clear.aspectRatio(1.08, contentMode: .fit)
                                    .overlay { PatternThumbnail(pattern: pattern) }.clipped()
                                    .overlay(alignment: .bottomLeading) {
                                        Text(pattern.category.rawValue).font(.faunBold(15))
                                            .padding(.horizontal, 9).padding(.vertical, 5)
                                            .background(PurlTheme.blush, in: Capsule()).padding(9)
                                    }
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(pattern.shownTitle).balletHeading(26).lineLimit(3).minimumScaleFactor(0.75)
                                    Text(pattern.designer.isEmpty ? "Add a designer" : pattern.designer)
                                        .font(.faun(17)).lineLimit(1)
                                    Text(pattern.difficulty.isEmpty ? pattern.notes : pattern.difficulty)
                                        .font(.faun(15)).lineLimit(1, reservesSpace: true)
                                        .foregroundStyle(.secondary)
                                }.padding(12)
                            }.foregroundStyle(PurlTheme.ink).background(PurlTheme.blush)
                                .clipShape(RoundedRectangle(cornerRadius: 20))
                        }.buttonStyle(.plain).contextMenu {
                            Button("Remove pattern", systemImage: "trash", role: .destructive) { deleting = pattern }
                        }
                    }
                }
                PhotoInput { _ = try store.importPatternImage($0) }
            }.padding(16)
        }.navigationTitle("Patterns").searchable(text: $query, prompt: "Search patterns")
            .scrollContentBackground(.hidden).background(PurlTheme.background)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Toggle("Sort by title", isOn: $alphabetical)
                        Picker("Category", selection: $category) {
                            Text("All patterns").tag(Optional<ProjectIcon>.none)
                            ForEach(ProjectIcon.allCases, id: \.self) { Text($0.rawValue).tag(Optional($0)) }
                        }
                        let designers = SavedPattern.designers(store.data.patterns ?? [])
                        if !designers.isEmpty {
                            Picker("Designer", selection: $designer) {
                                Text("All designers").tag(Optional<String>.none)
                                ForEach(designers, id: \.self) { Text($0).tag(Optional($0)) }
                            }
                        }
                    } label: {
                        Image(systemName: "line.3.horizontal.decrease.circle")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Import pattern", systemImage: "plus") { importing = true }
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf, .image]) { result in
                store.report { _ = try store.importPatternFile(result.get()) }
            }
            .confirmationDialog(
                "Remove this from your pattern shelf? Projects already using it keep their own guide.",
                isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                titleVisibility: .visible
            ) {
                Button("Remove pattern", role: .destructive) {
                    if let pattern = deleting {
                        store.report {
                            try store.changeData { $0.patterns?.removeAll { $0.id == pattern.id } }
                            store.removeUnusedPatterns([pattern.filename])
                            store.removeUnusedMedia([pattern.filename] + [pattern.imageFilename].compactMap { $0 } + (pattern.charts ?? []).compactMap(\.imageFilename))
                        }
                    }
                    deleting = nil
                }
            }
    }
}

@MainActor
struct PatternThumbnail: View {
    let pattern: SavedPattern
    @State private var image: UIImage?
    var body: some View {
        ZStack {
            PurlTheme.babyPink.opacity(0.25)
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                ProjectIconView(icon: pattern.category).padding(18)
            }
        }.clipped().task(id: pattern.filename) {
            if let filename = pattern.imageFilename {
                image = MediaFiles.preview(filename, maxSize: 500)
            } else {
                image = PDFDocument(url: AppStore.patternsDirectory.appendingPathComponent(pattern.filename))?.page(
                    at: 0)?.thumbnail(of: CGSize(width: 300, height: 400), for: .mediaBox)
            }
        }
    }
}

@MainActor
private struct PatternLibraryDetail: View {
    @EnvironmentObject private var store: AppStore
    let patternID: UUID
    @State private var draft: SavedPattern?
    @State private var preview = false
    @State private var configuring = false
    @State private var chosenProject: UUID?
    @State private var destination: UUID?
    @State private var openProject = false
    @State private var replacingProject: UUID? = nil
    var body: some View {
        Group {
            if let pattern = store.data.patterns?.first(where: { $0.id == patternID }), let binding = Binding($draft) {
                Form {
                    Section {
                        PatternThumbnail(pattern: pattern).frame(height: 190)
                        Button("Open original") { preview = true }
                    }
                    Section("Pattern details") {
                        TextField("Title", text: binding.title)
                        ChoiceField(
                            "Designer", text: binding.designer,
                            options: SavedPattern.designers(store.data.patterns ?? []))
                        Picker("Category", selection: binding.category) {
                            ForEach(ProjectIcon.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                        TextField("Difficulty", text: binding.difficulty)
                        TextField("Notes", text: binding.notes, axis: .vertical)
                        Button("Save details") {
                            store.report { try saveDetails() }
                        }.disabled(binding.wrappedValue.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    Section("Knit this pattern") {
                        Button("Start a new project") { use(pattern, projectID: nil) }
                        Menu("Use in an existing project") {
                            ForEach(store.data.projects) { project in
                                Button(project.name) {
                                    if project.pattern != nil {
                                        replacingProject = project.id
                                    } else {
                                        use(pattern, projectID: project.id)
                                    }
                                }
                            }
                        }.disabled(store.data.projects.isEmpty)
                        Text(pattern.isReady ? "Your checked sections and charts are saved, so there is nothing to scan or type again." : "Scan the source for sections and charts, then check the results before saving.").font(
                            .caption
                        ).foregroundStyle(.secondary)
                        if !pattern.isPDF {
                            Menu("Add only as a chart image") {
                                ForEach(store.data.projects) { project in
                                    Button(project.name) {
                                        var chart = KnittingChart(name: pattern.shownTitle)
                                        chart.imageFilename = pattern.filename
                                        store.report {
                                            try store.changeProject(project.id) {
                                                $0.charts = ($0.charts ?? []) + [chart]
                                            }
                                            destination = project.id
                                            openProject = true
                                        }
                                    }
                                }
                            }.disabled(store.data.projects.isEmpty)
                        }
                    }
                }.scrollContentBackground(.hidden).background(PurlTheme.background)
                    .sheet(isPresented: $preview) {
                    if pattern.isPDF {
                        PDFSheet(url: AppStore.patternsDirectory.appendingPathComponent(pattern.filename), page: 1)
                    } else {
                        PatternImageSheet(filename: pattern.filename, title: pattern.shownTitle)
                    }
                }
            } else {
                ProgressView()
            }
        }.navigationTitle("Pattern details").navigationBarTitleDisplayMode(.inline)
            .onAppear { draft = store.data.patterns?.first { $0.id == patternID } }
            .confirmationDialog(
                "Replace this project's guide? The current checklist will be replaced; counters and total time stay unchanged. The previous pattern remains on your shelf.",
                isPresented: Binding(get: { replacingProject != nil }, set: { if !$0 { replacingProject = nil } }),
                titleVisibility: .visible
            ) {
                Button("Use this pattern", role: .destructive) {
                    if let id = replacingProject,
                        let pattern = store.data.patterns?.first(where: { $0.id == patternID })
                    {
                        use(pattern, projectID: id)
                    }
                    replacingProject = nil
                }
            }
            .sheet(isPresented: $configuring, onDismiss: { if destination != nil { openProject = true } }) {
                if let pattern = store.data.patterns?.first(where: { $0.id == patternID }) {
                    PatternSetup(projectID: chosenProject, source: pattern) { destination = $0 }
                }
            }
            .navigationDestination(isPresented: $openProject) {
                if let destination { ProjectView(projectID: destination) }
            }
    }
    private func saveDetails() throws {
        guard let draft else { return }
        // A pattern keeps its name when the title is cleared.
        let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        try store.changeData {
            guard let i = $0.patterns?.firstIndex(where: { $0.id == patternID }) else { return }
            if !title.isEmpty { $0.patterns?[i].title = title }
            $0.patterns?[i].designer = draft.designer
            $0.patterns?[i].category = draft.category
            $0.patterns?[i].difficulty = draft.difficulty
            $0.patterns?[i].notes = draft.notes
        }
    }
    /// The new project takes its name and details from what is on the page, saved or not.
    private func use(_ pattern: SavedPattern, projectID: UUID?) {
        store.report {
            try saveDetails()
            chosenProject = projectID
            destination = nil
            configuring = true
        }
    }
}

@MainActor
private struct PatternImageSheet: View {
    @Environment(\.dismiss) private var dismiss
    let filename: String
    let title: String
    @State private var photo: UIImage?
    var body: some View {
        NavigationStack {
            ScrollView {
                if let photo { Image(uiImage: photo).resizable().scaledToFit().padding() }
            }.navigationTitle(title).navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Done") { dismiss() } }
                .task { photo = MediaFiles.preview(filename, maxSize: 3000) }
        }
    }
}
