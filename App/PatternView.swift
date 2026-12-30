import PDFKit
import SwiftUI
import UniformTypeIdentifiers

private struct PDFLocation: Identifiable {
    let id = UUID()
    let url: URL
    let page: Int
}

@MainActor
struct PatternView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: AppStore
    let projectID: UUID
    @State private var importing = false
    @State private var rescan: SavedPattern?
    @State private var confirmReplace = false
    @State private var reviewing = false
    @State private var editingStep: GuideStep?
    @State private var pdfLocation: PDFLocation?
    @State private var confirmRebuild = false
    @State private var savedToShelf = false

    private var guide: PatternGuide? { store.project(projectID)?.pattern }

    var body: some View {
        List {
            if let guide {
                Section {
                    Text(guide.displayName).font(.faunBold(21, relativeTo: .headline))
                    if !guide.steps.isEmpty {
                        Button("Back to project", systemImage: "book") { dismiss() }
                    }
                    Label(
                        guide.reviewed ? "Reviewed checklist" : "Draft · review before knitting",
                        systemImage: guide.reviewed ? "checkmark.seal" : "exclamationmark.circle"
                    )
                    .foregroundStyle(guide.reviewed ? .secondary : PurlTheme.rose)
                    if !guide.sizeNote.isEmpty { Text(guide.sizeNote).font(.faun(18, relativeTo: .subheadline)) }
                    Text("\(guide.steps.filter(\.isComplete).count) of \(guide.steps.count) steps complete")
                        .font(.faun(16, relativeTo: .footnote)).foregroundStyle(.secondary)
                    Button(guide.sizing?.selected.map { "Size \($0) · Review notes & size" } ?? "Choose size & review notes", systemImage: "pencil.and.list.clipboard") { reviewing = true }
                    Button("Open original PDF", systemImage: "doc.text.magnifyingglass") { openPDF(page: 1) }
                    Button("Rebuild guide as pattern stages", systemImage: "arrow.triangle.2.circlepath") {
                        confirmRebuild = true
                    }
                    if guide.isDated {
                        Text("Patterns are read more carefully now. Rebuild to pick up missed ribbing and repeat counts. You keep your place in sections that match.")
                            .font(.faun(16, relativeTo: .footnote))
                    }
                    Button("Save sections to my pattern shelf", systemImage: "books.vertical") {
                        store.report {
                            try store.saveGuideToShelf(projectID: projectID)
                            savedToShelf = true
                        }
                    }
                    if savedToShelf {
                        Text("Saved. Next time, choose this pattern from your shelf to start straight away.")
                            .font(.faun(16, relativeTo: .footnote)).foregroundStyle(.secondary)
                    }
                    if guide.previousSteps != nil {
                        Button("Restore guide from before last rebuild") {
                            store.report {
                                try store.changeProject(projectID) { project in
                                    guard let previous = project.pattern?.restoringPrevious() else { return }
                                    project.pattern = previous
                                }
                            }
                        }
                    }
                }
                if let reference = guide.referenceText, !reference.isEmpty {
                    Section {
                        DisclosureGroup("Materials, sizing & reference") {
                            Text(reference).font(.faun(18, relativeTo: .subheadline)).textSelection(.enabled)
                        }
                    }
                }
                Section {
                    Text(
                        "Check remaining alternatives, charts and shaping against the PDF. Edit section always opens the original wording."
                    )
                    .font(.faun(16, relativeTo: .footnote)).foregroundStyle(.secondary)
                }
                Section(
                    header: Text("Your step-by-step checklist"),
                    footer: Text(
                        "Use Edit to reorder or remove steps. Checking a step does not change your row counters.")
                ) {
                    ForEach(Array(guide.steps.enumerated()), id: \.element.id) { index, step in
                        HStack(alignment: .top, spacing: 12) {
                            Button {
                                store.report {
                                    try store.changeProject(projectID) { project in
                                        guard let i = project.pattern?.steps.firstIndex(where: { $0.id == step.id })
                                        else { return }
                                        project.pattern?.steps[i].isComplete.toggle()
                                    }
                                }
                            } label: {
                                Image(systemName: step.isComplete ? "checkmark.circle.fill" : "circle")
                                    .font(.faun(27, relativeTo: .title2)).foregroundStyle(step.isComplete ? PurlTheme.rose : .secondary)
                                    .frame(width: 36, height: 44)
                            }.buttonStyle(.borderless)
                                .accessibilityLabel(
                                    step.isComplete ? "Mark step \(index + 1) incomplete" : "Complete step \(index + 1)"
                                )
                            VStack(alignment: .leading, spacing: 7) {
                                Text(
                                    "STAGE \(index + 1) · PAGES \((step.sourcePages ?? [step.pageNumber]).map(String.init).joined(separator:", "))"
                                ).font(.faunBold(14, relativeTo: .caption2)).foregroundStyle(.secondary)
                                Text(guide.wording(step.title)).font(.faunBold(21, relativeTo: .headline)).strikethrough(step.isComplete)
                                if let c = store.project(projectID)?.charts?.first(where: { $0.id == step.chartID }) {
                                    Label(c.name, systemImage: "square.grid.3x3").font(.faunBold(15, relativeTo: .caption))
                                }
                                Text(guide.wording(step.instruction)).font(.faun(18, relativeTo: .subheadline)).foregroundStyle(.secondary).lineLimit(5)
                                HStack {
                                    Button("Read / edit") { editingStep = step }.buttonStyle(.borderless)
                                    Spacer()
                                    Button("Source PDF") { openPDF(page: step.pageNumber) }.buttonStyle(.borderless)
                                }.font(.faun(15, relativeTo: .caption))
                                if index + 1 < guide.steps.count && step.castOn == nil && step.chartID == nil
                                    && guide.steps[index + 1].castOn == nil && guide.steps[index + 1].chartID == nil
                                {
                                    Button("Join with next stage") {
                                        store.report {
                                            try store.changeProject(projectID) { project in
                                                guard var steps = project.pattern?.steps,
                                                    let i = steps.firstIndex(where: { $0.id == step.id }),
                                                    i + 1 < steps.count
                                                else { return }
                                                let next = steps.remove(at: i + 1)
                                                steps[i].instruction += "\n\n" + next.instruction
                                                steps[i].sourcePages = Array(
                                                    Set(
                                                        (steps[i].sourcePages ?? [steps[i].pageNumber])
                                                            + (next.sourcePages ?? [next.pageNumber]))
                                                ).sorted()
                                                steps[i].isComplete = steps[i].isComplete && next.isComplete
                                                project.pattern?.steps = steps
                                                project.pattern?.reviewed = false
                                            }
                                        }
                                    }.font(.faun(15, relativeTo: .caption)).buttonStyle(.borderless)
                                }
                            }.padding(.vertical, 5)
                        }
                    }
                    .onMove { source, destination in
                        store.report {
                            try store.changeProject(projectID) {
                                $0.pattern?.steps.move(fromOffsets: source, toOffset: destination)
                            }
                        }
                    }
                    .onDelete { offsets in
                        store.report {
                            try store.changeProject(projectID) {
                                $0.pattern?.steps.remove(atOffsets: offsets)
                                $0.pattern?.reviewed = false
                            }
                        }
                    }
                    Button("Add a step", systemImage: "plus.circle") {
                        editingStep = GuideStep(title: "", instruction: "", pageNumber: 1)
                    }
                }
            } else {
                Section {
                    ContentUnavailableView {
                        Label("Bring your knitting pattern", systemImage: "doc.text.viewfinder")
                    } description: {
                        Text("Choose a PDF or photo, or scan paper pages to find charts and written sections.")
                    }
                }
            }
            Section {
                Button(guide == nil ? "Scan a PDF or photo" : "Import another pattern", systemImage: "doc.viewfinder") {
                    if guide == nil { importing = true } else { confirmReplace = true }
                }
                if let guide {
                    Button("Rescan current PDF for charts", systemImage: "viewfinder") {
                        rescan = SavedPattern(title: guide.displayName, filename: guide.filename)
                    }
                }
            }
        }.scrollContentBackground(.hidden).background(PurlTheme.background)
        .navigationTitle("Pattern & guide").navigationBarTitleDisplayMode(.inline)
        .toolbar { if guide != nil { EditButton() } }
        .confirmationDialog(
            "Rebuild the guide? Your place is kept in sections that match, and changes you made to the steps are replaced. A copy of the current steps is kept so you can restore them.",
            isPresented: $confirmRebuild, titleVisibility: .visible
        ) {
            Button("Rebuild guide") {
                guard let guide else { return }
                store.report {
                    try store.changeProject(projectID) {
                        $0.pattern = guide.rebuilt(charts: $0.charts ?? [])
                    }
                }
            }
        }
        .confirmationDialog(
            "Replace this pattern and its checklist? Your counters and timer will stay as they are.",
            isPresented: $confirmReplace, titleVisibility: .visible
        ) {
            Button("Choose replacement", role: .destructive) { importing = true }
        }
        .sheet(isPresented: $importing) { PatternSetup(projectID: projectID) }
        .sheet(item: $rescan) { PatternSetup(projectID: projectID, source: $0) }
        .sheet(item: $editingStep) { step in
            SectionEditor(
                original: step, charts: store.project(projectID)?.charts ?? [], pageCount: guide?.pages.count ?? 1
            ) { edited in
                store.report {
                    try store.changeProject(projectID) { project in
                        if let i = project.pattern?.steps.firstIndex(where: { $0.id == edited.id }) {
                            project.pattern?.steps[i] = edited
                        } else {
                            project.pattern?.steps.append(edited)
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $reviewing) {
            if let guide { PatternReviewView(projectID: projectID, guide: guide) }
        }
        .sheet(item: $pdfLocation) { location in
            PDFSheet(url: location.url, page: location.page, projectID: projectID)
        }
    }

    private func openPDF(page: Int) {
        guard let guide else { return }
        pdfLocation = PDFLocation(url: AppStore.patternsDirectory.appendingPathComponent(guide.filename), page: page)
    }

}

@MainActor
struct PatternReviewView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let projectID: UUID
    let guide: PatternGuide
    @State private var sizing: PatternSizing
    @State private var sizeNote: String
    @State private var reviewed: Bool

    init(projectID: UUID, guide: PatternGuide) {
        self.projectID = projectID
        self.guide = guide
        _sizing = State(initialValue: guide.sizing ?? PatternSizing.suggested(guide.pages))
        _sizeNote = State(initialValue: guide.sizeNote)
        _reviewed = State(initialValue: guide.reviewed)
    }

    var body: some View {
        NavigationStack {
            Form {
                PatternSizeFields(sizing: $sizing, steps: guide.steps, expanded: true)
                Section {
                    ForEach(Array(guide.warnings.enumerated()), id: \.offset) { _, warning in
                        Text(warning).font(.faun(18, relativeTo: .subheadline))
                    }
                } header: {
                    Text("Before you follow the guide")
                }
                Section("Size notes") {
                    TextField("Optional notes about fit", text: $sizeNote, axis: .vertical)
                }
                Section {
                    Toggle("I checked the checklist against the PDF", isOn: $reviewed)
                } footer: {
                    Text("You can use the counters while your guide is still a draft.")
                }
            }.scrollContentBackground(.hidden).background(PurlTheme.background)
            .navigationTitle("Review your guide").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        store.report {
                            try store.changeProject(projectID) {
                                let old = $0.pattern?.sizing
                                $0.pattern?.sizing = sizing
                                $0.pattern?.resize(from: old)
                                $0.pattern?.sizeNote = sizeNote
                                $0.pattern?.reviewed = reviewed
                            }
                            dismiss()
                        }
                    }
                }
            }
        }
    }
}

@MainActor
struct PDFSheet: View {
    @Environment(\.dismiss) private var dismiss
    let url: URL
    let page: Int
    var projectID: UUID?
    @EnvironmentObject var store: AppStore
    @State private var reader = PDFView()
    @State private var editing = false
    @State private var selected: Int?
    @State private var revision = 0
    var body: some View {
        NavigationStack {
            PDFReader(url: url, page: selected ?? page, view: reader,
                      ink: projectID.flatMap { store.project($0)?.pattern?.pageInk } ?? [:])
                .id(revision)
                .navigationTitle("Original pattern").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        if projectID != nil {
                            Button("Mark up") {
                                if let doc = reader.document, let current = reader.currentPage {
                                    selected = doc.index(for: current) + 1
                                    editing = true
                                }
                            }
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                }
        }.sheet(isPresented: $editing) {
            if let projectID, let selected {
                PageMarkup(projectID: projectID, url: url, number: selected) { revision += 1 }
            }
        }
    }
}

private extension PatternStroke {
    var color: UIColor { tool == 0 ? UIColor.yellow.withAlphaComponent(0.38) : tool == 1 ? .systemRed : .black }
    var width: CGFloat { tool == 0 ? 0.026 : 0.004 }

}

private struct PageMarkup: View {
    let projectID: UUID
    let url: URL
    let number: Int
    let saved: () -> Void
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) var dismiss
    @State private var strokes = [PatternStroke]()
    @State private var drawing = false
    @State private var tool = 0
    @State private var image: UIImage?
    @State private var problem: String?
    var body: some View {
        NavigationStack {
            VStack {
                Picker("Tool", selection: $tool) {
                    Text("Highlight").tag(0)
                    Text("Strike").tag(1)
                    Text("Write").tag(2)
                }.pickerStyle(.segmented)
                if let image {
                    Image(uiImage: image).resizable().scaledToFit().overlay {
                        GeometryReader { geo in
                            Canvas { context, size in
                                for stroke in strokes {
                                    var path = Path()
                                    path.addLines(stroke.line.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) })
                                    context.stroke(path, with: .color(Color(uiColor: stroke.color)), style: StrokeStyle(lineWidth: size.width * stroke.width, lineCap: .round))
                                }
                            }.contentShape(Rectangle()).gesture(DragGesture(minimumDistance: 0).onChanged { event in
                                guard geo.size.width > 0, geo.size.height > 0 else { return }
                                if !drawing { strokes.append(PatternStroke(tool: tool, points: [])); drawing = true }
                                let point = CGPoint(x: min(1, max(0, event.location.x / geo.size.width)), y: min(1, max(0, event.location.y / geo.size.height)))
                                strokes[strokes.count - 1].points.append(point)
                            }.onEnded { _ in drawing = false })
                        }
                    }.clipped()
                }
                if let problem { Text(problem) }
                Button("Undo last mark") { _ = strokes.popLast() }.disabled(strokes.isEmpty || drawing)
            }.padding().navigationTitle("Page \(number)").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Save") {
                        do {
                            let bytes = try JSONEncoder().encode(strokes)
                            guard store.project(projectID)?.pattern?.filename == url.lastPathComponent else {
                                problem = "The project pattern changed. Reopen it before marking this page."
                                return
                            }
                            try store.changeProject(projectID) { project in
                                var ink = project.pattern?.pageInk ?? [:]
                                ink[number] = strokes.isEmpty ? nil : bytes
                                project.pattern?.pageInk = ink
                            }
                            saved()
                            dismiss()
                        } catch { problem = error.localizedDescription }
                    }.disabled(image == nil || drawing) }
                }
        }.task {
            guard let doc = PDFDocument(url: url), let page = doc.page(at: number - 1) else { problem = "Page unavailable"; return }
            if let data = store.project(projectID)?.pattern?.pageInk?[number] {
                guard let marks = try? JSONDecoder().decode([PatternStroke].self, from: data) else { problem = "Unable to read marks"; return }
                strokes = marks
            }
            let bounds = page.bounds(for: .cropBox)
            let rotated = page.rotation % 180 != 0
            let width = rotated ? bounds.height : bounds.width
            let height = rotated ? bounds.width : bounds.height
            guard width > 0, height > 0 else { problem = "Page unavailable"; return }
            let scale = min(1200 / width, 1600 / height)
            image = page.thumbnail(of: CGSize(width: width * scale, height: height * scale), for: .cropBox)
        }
    }
}

@MainActor
private struct PDFReader: UIViewRepresentable {
    let url: URL
    let page: Int
    let view: PDFView
    let ink: [Int: Data]
    func makeUIView(context: Context) -> PDFView {
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.autoScales = true
        view.backgroundColor = .systemBackground
        let doc = PDFDocument(url: url)
        for (number, data) in ink where number > 0 {
            guard let sheet = doc?.page(at: number - 1),
                  let strokes = try? JSONDecoder().decode([PatternStroke].self, from: data) else { continue }
            let bounds = sheet.bounds(for: .cropBox)
            let rotation = (sheet.rotation % 360 + 360) % 360
            for stroke in strokes {
                let mark = PDFAnnotation(bounds: bounds, forType: .ink, withProperties: nil)
                let path = UIBezierPath()
                for (i, p) in stroke.line.enumerated() {
                    let point = PatternStroke.pagePoint(p, rotation: rotation, size: bounds.size)
                    if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
                }
                let border = PDFBorder()
                border.lineWidth = stroke.width * (rotation % 180 == 0 ? bounds.width : bounds.height)
                mark.border = border
                mark.color = stroke.color
                mark.add(path)
                sheet.addAnnotation(mark)
            }
        }
        view.document = doc
        if let destination = doc?.page(at: max(1, page) - 1) { view.go(to: destination) }
        return view
    }
    func updateUIView(_ uiView: PDFView, context: Context) {}
}

@MainActor
struct PatternSizeFields: View {
    @State private var opened = false
    @Binding var sizing: PatternSizing
    let steps: [GuideStep]
    /// Shows the fields straight away, for someone who came here to choose a size.
    var expanded = false

    private var example: (original: String, filtered: String)? {
        guard sizing.selected != nil else { return nil }
        for step in steps {
            for line in step.instruction.components(separatedBy: .newlines) {
                let result = sizing.render(line)
                if result != line { return (line, result) }
            }
        }
        return nil
    }

    /// Wording such as 80 (84, 88) needs a size, even when the size names weren’t found.
    private var needed: Bool {
        !sizing.order.isEmpty || steps.contains { WorkWording.has(#"\d\s*[(\[]\s*\d+(?:[.,]\d+)?\s*[,;/)\]]|\d\s*/\s*\d+\s*/\s*\d"#, $0.instruction) }
    }

    var body: some View {
        if needed || opened || expanded {
            Section {
                fields
            } header: {
                Text("Pattern sizes")
            } footer: {
                Text("Check the order against the pattern. For S, M, L the middle size shows 84 in 80 (84, 88). Unmatched groups stay visible. Manual targets take priority. Choose All sizes to see the original.")
            }
        } else {
            Section {
                Button("My pattern has several sizes", systemImage: "ruler") { opened = true }
            }
        }
    }

    @ViewBuilder
    private var fields: some View {
        Text("Check or enter every size in the printed order, including sizes outside brackets.")
            .font(.faun(18, relativeTo: .subheadline))
        TextField("XS, S, M, L, XL", text: Binding(
            get: { sizing.order },
            set: { sizing.order = String($0.prefix(320)); sizing.selection = nil; opened = true }
        ), axis: .vertical)
        .autocorrectionDisabled()
        .textInputAutocapitalization(.characters)
        .accessibilityLabel("Size order")
        if !sizing.labels.isEmpty {
            Picker("My size", selection: $sizing.selection) {
                Text("All sizes").tag(nil as String?)
                ForEach(sizing.labels, id: \.self) { label in
                    Text(label).tag(Optional(label))
                }
            }.pickerStyle(.menu)
            if let selected = sizing.selected,
               let position = sizing.labels.firstIndex(of: selected) {
                Text("Size \(selected) · number \(position + 1) of \(sizing.labels.count)")
                    .foregroundStyle(PurlTheme.rose)
                if let example {
                    Text(example.filtered).fixedSize(horizontal: false, vertical: true)
                    DisclosureGroup("Compare with original") {
                        Text(example.original).fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    Text("No matching groups found. Check the size order or edit the section wording.")
                }
            }
        } else if !sizing.order.isEmpty {
            Text("Use 2–32 different labels, separated by commas or spaces. All sizes are shown for now.")
        }
    }
}
