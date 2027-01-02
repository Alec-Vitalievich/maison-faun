import PDFKit
import SwiftUI
import UniformTypeIdentifiers
import VisionKit

@MainActor
struct PatternSetup: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    var projectID: UUID?
    var source: SavedPattern? = nil
    var onSave: (UUID) -> Void = { _ in }
    @State private var stagedURL: URL?
    @State private var temporary = false
    @State private var files = false
    @State private var camera = false
    @State private var forceOCR = false
    @State private var reading: Task<PatternScan, Error>?
    @State private var progress = ""
    @State private var result: PatternScan?
    @State private var failure: String?
    @State private var editing: ChartProposal?
    @State private var countChecked = false
    @State private var draft: GuideBuilder.Draft?
    @State private var title = ""
    @State private var size = ""
    @State private var sizing = PatternSizing()
    @State private var section: GuideStep?
    @State private var preview = false
    @State private var readingCheck: ReadingCheck?
    @State private var previewPage = 1
    @State private var category: ProjectIcon?
    @State private var saving = false
    @State private var confirm = false
    @State private var started = false
    @State private var designer = ""
    @State private var ready: SavedPattern?

    private var candidates: [ChartProposal] { result?.proposals ?? [] }
    private var charts: [KnittingChart] { candidates.map { $0.chart(filename: nil) } }

    var body: some View {
        NavigationStack {
            Group {
                if let ready {
                    SavedPatternStart(pattern: ready, projectID: projectID) {
                        self.ready = nil
                        scan(ready)
                    } finish: { id in
                        onSave(id)
                        dismiss()
                    }
                } else if let draft {
                    sections(draft)
                } else if let result {
                    checkCharts(result)
                } else if reading != nil {
                    VStack(spacing: 22) {
                        FawnArt().frame(height: 142)
                        ProgressView()
                        Text(progress).font(.faunBold(21, relativeTo: .headline))
                        Text("Reading text and looking for charts on this iPhone.").font(.faun(18, relativeTo: .subheadline))
                        Button("Stop scan", role: .cancel) { reading?.cancel() }
                    }.multilineTextAlignment(.center).padding()
                        .frame(maxWidth: .infinity, maxHeight: .infinity).background(PurlTheme.background)
                } else {
                    chooseSource
                }
            }
            .navigationTitle(ready != nil ? "Saved pattern" : draft != nil ? "Check sections" : result == nil ? "Add pattern" : "Check charts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(draft != nil ? "Charts" : "Cancel") {
                        if draft != nil {
                            confirm = true
                        } else if ready != nil && source == nil {
                            ready = nil
                        } else {
                            reading?.cancel()
                            cleanup()
                            dismiss()
                        }
                    }.disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if stagedURL != nil && result != nil {
                        Button("Original", systemImage: "doc.text.magnifyingglass") { previewPage = 1; preview = true }
                    }
                }
            }
            .confirmationDialog(
                "Return to chart setup? This will rebuild your section edits.", isPresented: $confirm,
                titleVisibility: .visible
            ) {
                Button("Return to charts") { draft = nil }
            }
            .alert("Pattern import", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(failure ?? "")
            }
            .fileImporter(isPresented: $files, allowedContentTypes: [.pdf, .image]) { outcome in
                importFile(outcome)
            }
            .sheet(isPresented: $camera) {
                DocumentCamera { output in
                    camera = false
                    do { if let pages = try output.get() { try scannedPages(pages) } } catch {
                        failure = error.localizedDescription
                    }
                }.ignoresSafeArea()
            }
            .sheet(item: $editing) { item in
                if let url = stagedURL {
                    ChartAlignment(url: url, pageCount: result?.pages.count ?? 1, original: item) { revised in
                        if let i = candidates.firstIndex(where: { $0.id == revised.id }) {
                            result?.proposals[i] = revised
                        } else {
                            result?.proposals.append(revised)
                        }
                        countChecked = false
                    }
                }
            }
            .sheet(item: $section) { item in
                SectionEditor(original: item, charts: charts, pageCount: result?.pages.count ?? 1) { updated in
                    if let i = draft?.steps.firstIndex(where: { $0.id == updated.id }) {
                        draft?.steps[i] = updated
                    } else {
                        draft?.steps.append(updated)
                    }
                }
            }
            .sheet(isPresented: $preview) { if let url = stagedURL { PDFSheet(url: url, page: previewPage) } }
            .sheet(item: $readingCheck) { check in
                if let url = stagedURL {
                    ReadingEditor(check: check, url: url) { revised in
                        guard result?.confirmReading(check.id, text: revised) == true else { return false }
                        sizing = PatternSizing.suggested(result?.pages ?? [])
                        return true
                    }
                }
            }
        }
        .interactiveDismissDisabled(reading != nil || saving || result != nil)
        .onAppear {
            if !started, let source {
                started = true
                open(source)
            }
        }
        .onDisappear { if result == nil { reading?.cancel() } }
    }

    private var chooseSource: some View {
        Form {
            Section {
                Image("Garden").resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 15))
                Text("From pattern to project").balletHeading(31, relativeTo: .title2)
                Text(
                    "Check each chart and the written sections before saving. Your original stays available as you knit."
                ).font(.faun(18, relativeTo: .subheadline))
            }
            ShelfPicker { open($0) }
            Section("Choose your pattern") {
                Button("PDF or image from Files", systemImage: "folder") { files = true }
                if VNDocumentCameraViewController.isSupported {
                    Button("Scan paper pages", systemImage: "doc.viewfinder") { camera = true }
                }
                PhotoInput { data in
                    do { try photos([PatternSource.image(data)]) } catch { failure = error.localizedDescription }
                }.buttonStyle(.borderless)
            }
            if let sample = Bundle.main.url(forResource: "Blossom-Sampler", withExtension: "pdf") {
                Section {
                    Button("Try the Blossom Sampler", systemImage: "leaf") {
                        do {
                            let file = newURL()
                            try FileManager.default.copyItem(at: sample, to: file)
                            try begin(file, title: "Blossom Sampler")
                        } catch { failure = error.localizedDescription }
                    }
                } footer: {
                    Text("Practise with a 24-stitch swatch and two charts. You can cancel without creating a project.")
                }
            }
            Section {
                Toggle("Read all pages with OCR", isOn: $forceOCR)
                Text(
                    "Use this for scanned English instructions with selectable headers. For angled pages, use Scan paper pages. The detector looks for rectangular grids with visible lines and up to 100 rows and columns."
                ).font(.faun(16, relativeTo: .footnote))
            } footer: {
                Text("Up to 100 pages and 30 MB per PDF. Photos are stored with your pattern as PDF pages.")
            }
        }.scrollContentBackground(.hidden).background(PurlTheme.background)
    }

    private func checkCharts(_ scan: PatternScan) -> some View {
        List {
            Section {
                Text("How many charts?").balletHeading(31, relativeTo: .title2)
                Text(
                    "Found \(counted(candidates.count, "possible chart")) in \(counted(scan.pages.count, "page")). Open each one to check its edges and stitch count. Swipe to remove a table or partial chart."
                )
                TextField("Pattern title", text: $title)
                ChoiceField("Designer", text: $designer, options: SavedPattern.designers(store.data.patterns ?? []))
                TextField("Fit notes (optional)", text: $size)
            }
            if !scan.reviews.isEmpty {
                Section("Check scanned instructions") {
                    if scan.pendingCounts > 0 {
                        Text("Compare the highlighted counts and sizes with the original before continuing.")
                    }
                    ForEach(scan.reviews.filter { $0.needsDecision }) { check in
                        readingButton(check)
                    }
                    let others = scan.reviews.filter { !$0.needsDecision }
                    if !others.isEmpty {
                        DisclosureGroup("Stitch details to check (\(others.filter { $0.accepted == nil }.count))") {
                            ForEach(Set(others.map(\.page)).sorted(), id: \.self) { number in
                                let pageChecks = others.filter { $0.page == number }
                                DisclosureGroup("Page \(number) · \(pageChecks.filter { $0.accepted == nil }.count) left") {
                                    ForEach(pageChecks) { check in readingButton(check) }
                                }
                            }
                        }
                    }
                }
            }
            Section("Chart list") {
                ForEach(scan.warnings.filter { $0.contains("chart fragments") || $0.contains("second chart scan") }, id: \.self) { warning in
                    Label(warning, systemImage: "square.grid.3x3").font(.callout)
                }
                ForEach(candidates) { item in
                    Button {
                        editing = item
                    } label: {
                        HStack {
                            Image(systemName: item.confirmed ? "checkmark.circle.fill" : "square.grid.3x3")
                                .foregroundStyle(item.confirmed ? PurlTheme.sage : PurlTheme.thread)
                            VStack(alignment: .leading, spacing: 5) {
                                Text(item.title).font(.faunBold(21, relativeTo: .headline))
                                Text("Page \(item.page)  ·  \(item.grid.columns) stitches × \(item.grid.rows) rows")
                                    .font(.faun(15, relativeTo: .caption))
                                if item.needsEdges && !item.confirmed {
                                    Text("Check for cut-off edges").font(.faunBold(15, relativeTo: .caption))
                                }
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.faun(15, relativeTo: .caption))
                        }
                    }
                }.onDelete { offsets in
                    result?.proposals.remove(atOffsets: offsets)
                    countChecked = false
                }
                Button("Add a missed chart", systemImage: "plus.circle") {
                    let box = ChartCrop(left: 0.12, top: 0.25, width: 0.76, height: 0.45)
                    editing = ChartProposal(
                        page: candidates.last?.page ?? 1, title: "Chart \(candidates.count+1)",
                        grid: DetectedGrid(rows: 10, columns: 10, crop: box))
                }
                Toggle(
                    candidates.isEmpty
                        ? "This pattern has no charts"
                        : candidates.count == 1 ? "I checked the chart" : "I checked all \(candidates.count) charts",
                    isOn: $countChecked
                )
                .disabled(!candidates.allSatisfy(\.confirmed))
                let open = candidates.filter { !$0.confirmed }.count
                if open > 0 {
                    Text("First open and confirm \(open == candidates.count ? (open == 1 ? "the chart" : "each chart") : "the \(counted(open, "chart")) left").")
                        .font(.faun(17, relativeTo: .footnote)).foregroundStyle(PurlTheme.ink)
                }
            }
            Section {
                Button {
                    draft = PatternPlan.make(pages: scan.pages, charts: charts)
                } label: {
                    Text("Review instructions").frame(maxWidth: .infinity)
                }
                .buttonStyle(PurlPrimaryButtonStyle()).disabled(
                    scan.pendingCounts > 0 || !countChecked || !candidates.allSatisfy(\.confirmed) || trimmed.isEmpty)
                if scan.pendingCounts > 0 {
                    Text("Check \(scan.pendingCounts) highlighted readings above to unlock the guide.").font(.footnote)
                }
            }
        }.scrollContentBackground(.hidden).background(PurlTheme.background)
    }

    private func readingButton(_ check: ReadingCheck) -> some View {
        Button { readingCheck = check } label: {
            VStack(alignment: .leading, spacing: 4) {
                Label("Page \(check.page) · \(check.reason)",
                      systemImage: check.accepted == nil ? "exclamationmark.triangle" : "checkmark.circle.fill")
                    .font(.headline).foregroundStyle(check.accepted == nil ? PurlTheme.thread : PurlTheme.sage)
                Text(check.accepted ?? check.original).font(.callout).lineLimit(2).foregroundStyle(PurlTheme.ink)
            }
        }
    }

    private var trimmed: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func sections(_ value: GuideBuilder.Draft) -> some View {
        List {
            Section {
                Text(trimmed).balletHeading(31, relativeTo: .title2)
                Text(
                    "Tap a section to check its chart, cast-on target or row count. Reorder with Edit. Keep your size and any simultaneous shaping in mind."
                ).font(.faun(18, relativeTo: .subheadline))
                DisclosureGroup("Scan notes") {
                    ForEach(Array(((result?.warnings ?? []) + value.warnings).enumerated()), id: \.offset) {
                        _, message in Text(message).font(.faun(16, relativeTo: .footnote))
                    }
                }
                if !value.reference.isEmpty {
                    DisclosureGroup("Other pattern text") {
                        Text(value.reference).font(.faun(16, relativeTo: .footnote)).textSelection(.enabled)
                    }
                }
                EditButton()
            }
            PatternSizeFields(sizing: $sizing, steps: value.steps)
            if let scan = result {
                let remaining = scan.reviews.filter { $0.accepted == nil }
                if !remaining.isEmpty {
                    Section("Before knitting") {
                        Text("Some stitch readings still need a check. Go back to Charts to edit the scan before making section changes.")
                        let numbers = Set(remaining.map(\.page)).sorted()
                        ForEach(numbers, id: \.self) { page in
                            Button("View original page \(page)") { previewPage = page; preview = true }
                        }
                    }
                }
            }
            Section(counted(value.steps.count, "section")) {
                ForEach(value.steps) { step in
                    Button {
                        section = step
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(sizing.render(step.title)).font(.faunBold(21, relativeTo: .headline))
                            if let c = charts.first(where: { $0.id == step.chartID }) {
                                Label(c.name, systemImage: "square.grid.3x3").font(.caption.weight(.semibold))
                            }
                            if let stop = step.stopText(in: charts, sizing: sizing) {
                                Label(stop, systemImage: "flag.checkered").font(.caption.weight(.semibold))
                            }
                            if let issue = StitchBalance.discrepancy(sizing.render(step.instruction)) {
                                Label(issue, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(PurlTheme.thread)
                            }
                            if let count = step.castOn {
                                Text((count.target ?? sizing.castTarget(step)).map { "Cast on \($0) stitches" } ?? "Choose a cast-on target").font(
                                    .caption.bold())
                            }
                            if !step.instruction.isEmpty {
                                Text(sizing.render(step.instruction)).lineLimit(4).font(.faun(18, relativeTo: .subheadline)).foregroundStyle(PurlTheme.ink)
                            }
                        }
                    }
                }.onDelete { draft?.steps.remove(atOffsets: $0) }
                    .onMove { draft?.steps.move(fromOffsets: $0, toOffset: $1) }
                Button("Add section", systemImage: "plus") {
                    section = GuideStep(title: "", instruction: "", pageNumber: 1)
                }
            }
            if !value.skipped.isEmpty {
                Section {
                    ForEach(value.skipped) { line in
                        Button {
                            add(line)
                        } label: {
                            Label(sizing.render(line.text), systemImage: "plus.circle")
                        }
                    }
                } header: {
                    Text("Did we miss any of these?")
                } footer: {
                    Text("This wording was left out of your sections. Tap a line to add it, then use Edit to move it.")
                }
            }
            Section {
                if let id = projectID, store.project(id)?.pattern != nil {
                    Text(
                        "Saving replaces your current guide and its section progress. The original pattern, counters, charts and timer stay saved."
                    ).font(.faun(16, relativeTo: .footnote))
                }
                Button {
                    save()
                } label: {
                    Text(saving ? "Saving…" : projectID == nil ? "Create project" : "Save pattern & charts").frame(
                        maxWidth: .infinity)
                }.buttonStyle(PurlPrimaryButtonStyle()).disabled(saving)
            }
        }.scrollContentBackground(.hidden).background(PurlTheme.background)
    }

    private func add(_ line: GuideBuilder.SkippedLine) {
        var step = GuideStep(
            title: WorkWording.fabric(line.text) ?? "Extra section", instruction: line.text, pageNumber: line.page)
        step.apply(WorkWording.targets(line.text, chart: false))
        let place = draft?.steps.lastIndex { $0.pageNumber <= line.page }.map { $0 + 1 } ?? 0
        draft?.steps.insert(step, at: place)
        draft?.skipped.removeAll { $0.id == line.id }
    }

    /// Patterns you have checked before start straight away. Others are scanned from the shelf.
    private func open(_ pattern: SavedPattern) {
        if pattern.isReady { ready = pattern } else { scan(pattern) }
    }
    private func scan(_ pattern: SavedPattern) {
        do {
            designer = pattern.designer
            category = pattern.category
            if pattern.isPDF {
                cleanup()
                try begin(AppStore.patternsDirectory.appendingPathComponent(pattern.filename), title: pattern.shownTitle)
            } else if let image = MediaFiles.preview(pattern.filename, maxSize: 3000) {
                try photos([image], name: pattern.shownTitle)
            } else {
                throw PurlError.message("The saved photo could not be opened.")
            }
        } catch { failure = error.localizedDescription }
    }

    private func importFile(_ outcome: Result<URL, Error>) {
        do {
            let url = try outcome.get()
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            guard (try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) <= 40_000_000 else {
                throw PurlError.message("Choose a PDF under 30 MB or a photo under 40 MB.")
            }
            let data = try Data(contentsOf: url)
            let name = url.deletingPathExtension().lastPathComponent
            if let saved = store.savedPattern(matching: data) {
                open(saved)
            } else if data.starts(with: Data("%PDF-".utf8)) {
                let file = newURL()
                try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                try begin(file, title: name)
            } else {
                try photos([PatternSource.image(data)], name: name)
            }
        } catch { failure = error.localizedDescription }
    }
    private func newURL() -> URL {
        cleanup()
        let u = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        stagedURL = u
        temporary = true
        return u
    }
    private func cleanup() {
        if temporary, let stagedURL { try? FileManager.default.removeItem(at: stagedURL) }
        temporary = false
    }
    private func scannedPages(_ scan: VNDocumentCameraScan) throws {
        let file = newURL()
        guard scan.pageCount > 0 else { throw PurlError.message("No pages captured.") }
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 600, height: 800))
        try renderer.writePDF(to: file) { context in
            for index in 0..<scan.pageCount {
                autoreleasepool {
                    let image = scan.imageOfPage(at: index)
                    let factor = min(1, 2400 / max(1, image.size.width, image.size.height))
                    let box = CGRect(x: 0, y: 0, width: image.size.width * factor, height: image.size.height * factor)
                    context.beginPage(withBounds: box, pageInfo: [:])
                    image.draw(in: box)
                }
            }
        }
        try begin(file, title: "Scanned pattern")
    }
    private func photos(_ images: [UIImage], name: String = "My pattern") throws {
        let file = newURL()
        try PatternSource.photoPDF(images, destination: file)
        try begin(file, title: name)
    }
    private func begin(_ url: URL, title: String) throws {
        guard (try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) <= 30_000_000 else {
            throw PurlError.message("Please keep the PDF under 30 MB. Try fewer pages.")
        }
        stagedURL = url
        progress = "Opening your pattern…"
        let ocr = forceOCR
        let job = Task.detached(priority: .userInitiated) {
            try PDFScanner.scan(url: url, title: title, forceOCR: ocr) { page, total in
                Task { @MainActor in progress = "Reading page \(page) of \(total)" }
            }
        }
        reading = job
        Task { @MainActor in
            defer { reading = nil }
            do {
                let scan = try await job.value
                if !job.isCancelled {
                    self.title = scan.title
                    sizing = PatternSizing.suggested(scan.pages)
                    if designer.isEmpty {
                        designer = PatternPlan.designer(
                            scan.pages, known: SavedPattern.designers(store.data.patterns ?? []))
                    }
                    result = scan
                }
            } catch is CancellationError { cleanup() } catch {
                cleanup()
                failure = error.localizedDescription
            }
        }
    }
    private func save() {
        guard let draft, let result, let url = stagedURL else { return }
        saving = true
        defer { saving = false }
        do {
            let id = try store.savePatternScan(
                scan: result, draft: draft, title: trimmed, designer: designer, size: size, sizing: sizing,
                url: url, temporary: temporary, projectID: projectID, icon: category ?? .sweater)
            cleanup()
            onSave(id)
            dismiss()
        } catch { failure = error.localizedDescription }
    }
}

@MainActor
extension AppStore {
    func savePatternScan(
        scan: PatternScan, draft: GuideBuilder.Draft, title: String, designer: String, size: String, sizing: PatternSizing,
        url: URL, temporary: Bool, projectID: UUID?, icon: ProjectIcon
    ) throws -> UUID {
        try Self.prepareDirectories()
        let filename = temporary ? UUID().uuidString + ".pdf" : url.lastPathComponent
        let id = projectID ?? UUID()
        var media = [Int: String]()
        do {
            if temporary {
                try Data(contentsOf: url).write(
                    to: Self.patternsDirectory.appendingPathComponent(filename),
                    options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            }
            var charts: [KnittingChart] = []
            for item in scan.proposals {
                guard item.confirmed else { throw PurlError.message("Check each grid first.") }
                if media[item.page] == nil {
                    media[item.page] = try autoreleasepool {
                        let preview = try PatternSource.page(url, number: item.page, pixels: 2800)
                        guard let bytes = preview.jpegData(compressionQuality: 0.98) else {
                            throw PurlError.message("Could not save a chart page.")
                        }
                        return try saveImage(bytes)
                    }
                }
                charts.append(item.chart(filename: media[item.page]))
            }
            var guide = PatternGuide(
                filename: filename, displayName: title, pages: scan.pages, steps: draft.steps,
                warnings: scan.warnings + draft.warnings + scan.reviews.filter { $0.accepted == nil }.map {
                    "Page \($0.page) · \($0.reason)"
                }, sizeNote: size, sizing: sizing, reviewed: true,
                referenceText: draft.reference, builderVersion: GuideBuilder.version)
            guide.resize(from: nil)
            try changeData { [guide] data in
                if projectID == nil {
                    var project = KnittingProject(id: id, name: String(title.prefix(200)))
                    project.icon = icon
                    project.counters[0].countsTowardStatistics = true
                    project.counters[1].countsTowardStatistics = false
                    data.projects.append(project)
                }
                guard let p = data.projects.firstIndex(where: { $0.id == id }) else {
                    throw PurlError.message("Project unavailable.")
                }
                for pattern in [data.projects[p].pattern, guide].compactMap({ $0 }) {
                    if !(data.patterns ?? []).contains(where: { $0.filename == pattern.filename }) {
                        data.patterns =
                            (data.patterns ?? []) + [
                                SavedPattern(title: pattern.displayName, category: icon, filename: pattern.filename)
                            ]
                    }
                }
                if let i = data.patterns?.firstIndex(where: { $0.filename == guide.filename }) {
                    data.patterns?[i].keep(guide, charts: charts)
                    data.patterns?[i].title = title
                    let name = designer.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !name.isEmpty { data.patterns?[i].designer = name }
                }
                var saved = guide
                if let original = data.projects[p].pattern, original.filename == guide.filename {
                    saved.previousSteps = original.steps
                }
                data.projects[p].pattern = saved
                data.projects[p].recentUse = Date()
                data.projects[p].charts = (data.projects[p].charts ?? []) + charts
            }
            return id
        } catch {
            removeUnusedMedia(Array(media.values))
            if temporary { removeUnusedPatterns([filename]) }
            throw error
        }
    }
}

private struct DocumentCamera: UIViewControllerRepresentable {
    let completion: (Result<VNDocumentCameraScan?, Error>) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(completion: completion) }
    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let view = VNDocumentCameraViewController()
        view.delegate = context.coordinator
        return view
    }
    func updateUIViewController(_ uiViewController: VNDocumentCameraViewController, context: Context) {}
    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let completion: (Result<VNDocumentCameraScan?, Error>) -> Void
        init(completion: @escaping (Result<VNDocumentCameraScan?, Error>) -> Void) { self.completion = completion }
        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            completion(.success(nil))
        }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
            completion(.failure(error))
        }
        func documentCameraViewController(
            _ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan
        ) {
            guard scan.pageCount <= 100 else {
                completion(.failure(PurlError.message("Scan up to 100 pages.")))
                return
            }
            completion(.success(scan))
        }
    }
}

/// The crop is taken from the unchanged PDF. A scan suggestion is never applied on dismiss.
private struct ReadingEditor: View {
    @Environment(\.dismiss) private var dismiss
    let check: ReadingCheck
    let url: URL
    let confirm: (String) -> Bool
    @State private var wording: String
    @State private var crop: UIImage?
    @State private var original = false
    @State private var failed = false

    init(check: ReadingCheck, url: URL, confirm: @escaping (String) -> Bool) {
        self.check = check
        self.url = url
        self.confirm = confirm
        _wording = State(initialValue: check.accepted ?? check.original)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Original · page \(check.page)") {
                    if let crop {
                        Image(uiImage: crop).resizable().scaledToFit().accessibilityLabel("Source line with neighbouring text")
                    }
                    Button("Open full page") { original = true }
                }
                Section("Compare readings") {
                    Text(check.reason).font(.headline)
                    Button { wording = check.original } label: {
                        VStack(alignment: .leading) {
                            Text("First scan").font(.caption)
                            Text(check.original).foregroundStyle(.primary)
                        }
                    }
                    if let other = check.other {
                        Button { wording = other } label: {
                            VStack(alignment: .leading) {
                                Text("Second scan").font(.caption)
                                Text(other).foregroundStyle(.primary)
                            }
                        }
                    }
                }
                Section("Use in my guide") {
                    TextField("Enter one complete line", text: $wording, axis: .vertical)
                        .autocorrectionDisabled().textInputAutocapitalization(.never)
                    if let choices = ReadingAudit.separatedCounts(wording) {
                        Button("Separate these counts by size") { wording = choices }
                        Text("Only use this when the numbers are separate sizes in the original.").font(.footnote)
                    }
                    if failed { Text("Unable to update the line. Reopen it and try again.") }
                    Text("Keep every size in the line. The original PDF stays unchanged.").font(.footnote)
                }
            }
            .navigationTitle("Check reading")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Confirm") {
                        if confirm(wording) { dismiss() } else { failed = true }
                    }.disabled(wording.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                               wording.rangeOfCharacter(from: .newlines) != nil)
                }
            }
            .sheet(isPresented: $original) { PDFSheet(url: url, page: check.page) }
            .task {
                guard let image = try? PatternSource.page(url, number: check.page, pixels: 2200),
                      let cg = image.cgImage else { return }
                let b = check.bounds
                let w = Double(cg.width), h = Double(cg.height)
                let rect = CGRect(x: (b.left-0.04)*w, y: (b.top-b.height)*h,
                                  width: (b.width+0.08)*w, height: 3*b.height*h)
                if let part = cg.cropping(to: rect.integral) { crop = UIImage(cgImage: part) }
            }
        }
    }
}
