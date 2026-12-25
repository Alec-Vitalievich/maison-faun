import SwiftUI

/// A text field that also offers what you have used before.
@MainActor
struct ChoiceField: View {
    let title: String
    @Binding var text: String
    let options: [String]

    init(_ title: String, text: Binding<String>, options: [String]) {
        self.title = title
        _text = text
        self.options = Array(options.prefix(40))
    }
    var body: some View {
        HStack {
            TextField(title, text: $text)
            if !options.isEmpty {
                Menu {
                    ForEach(options, id: \.self) { option in Button(option) { text = option } }
                } label: {
                    Image(systemName: "chevron.down.circle").frame(width: 34, height: 34).contentShape(Rectangle())
                }.buttonStyle(.borderless).accessibilityLabel("Saved choices for \(title)")
            }
        }
    }
}

/// Patterns already on the shelf, offered before asking for a file.
@MainActor
struct ShelfPicker: View {
    @EnvironmentObject private var store: AppStore
    let choose: (SavedPattern) -> Void
    @State private var query = ""
    @State private var all = false
    private var patterns: [SavedPattern] {
        (store.data.patterns ?? []).filter {
            query.isEmpty || "\($0.title) \($0.designer)".localizedCaseInsensitiveContains(query)
        }.sorted { $0.createdAt > $1.createdAt }
    }
    var body: some View {
        if !(store.data.patterns ?? []).isEmpty {
            Section("From your pattern shelf") {
                if (store.data.patterns ?? []).count > 4 { TextField("Search title or designer", text: $query) }
                ForEach(all ? patterns : Array(patterns.prefix(4))) { pattern in
                    Button {
                        choose(pattern)
                    } label: {
                        HStack(spacing: 12) {
                            PatternThumbnail(pattern: pattern).frame(width: 40, height: 48)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(pattern.shownTitle).font(.faunBold(20, relativeTo: .headline)).lineLimit(2)
                                Text(
                                    [pattern.designer, pattern.isReady ? "Ready to knit" : "Needs a scan"]
                                        .filter { !$0.isEmpty }.joined(separator: " · ")
                                ).font(.faun(16, relativeTo: .caption)).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                if !all && patterns.count > 4 { Button("Show all \(patterns.count)") { all = true } }
            }
        }
    }
}

/// Starts from sections and charts that were checked the first time.
@MainActor
struct SavedPatternStart: View {
    @EnvironmentObject private var store: AppStore
    let pattern: SavedPattern
    let projectID: UUID?
    let scanAgain: () -> Void
    let finish: (UUID) -> Void
    @State private var sizing: PatternSizing
    @State private var failure: String?

    init(pattern: SavedPattern, projectID: UUID?, scanAgain: @escaping () -> Void, finish: @escaping (UUID) -> Void) {
        self.pattern = pattern
        self.projectID = projectID
        self.scanAgain = scanAgain
        self.finish = finish
        _sizing = State(initialValue: pattern.guide?.sizing ?? PatternSizing())
    }
    private var steps: [GuideStep] { pattern.guide?.steps ?? [] }
    var body: some View {
        List {
            Section {
                Text(pattern.shownTitle).balletHeading(31, relativeTo: .title2)
                if !pattern.designer.isEmpty { Text(pattern.designer).font(.faunBold(19, relativeTo: .headline)) }
                Text("Your checked sections and charts are saved with this pattern, so it is ready to start.")
                    .font(.faun(18, relativeTo: .subheadline))
            }
            PatternSizeFields(sizing: $sizing, steps: steps)
            Section(counted(steps.count, "section")) {
                ForEach(steps) { step in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(sizing.render(step.title)).font(.faunBold(20, relativeTo: .headline))
                        if let stop = step.stopText(in: pattern.charts ?? [], sizing: sizing) {
                            Text(stop).font(.faun(16, relativeTo: .caption)).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Section {
                if let id = projectID, store.project(id)?.pattern != nil {
                    Text("This replaces your current guide and its section progress. Counters, charts and timer stay saved.")
                        .font(.faun(16, relativeTo: .footnote))
                }
                Button {
                    do { finish(try store.startProject(from: pattern, sizing: sizing, projectID: projectID)) } catch {
                        failure = error.localizedDescription
                    }
                } label: {
                    Text(projectID == nil ? "Create project" : "Use this pattern").frame(maxWidth: .infinity)
                }.buttonStyle(PurlPrimaryButtonStyle())
                Button("Scan the pattern again", systemImage: "viewfinder", action: scanAgain)
                if let failure { Text(failure).foregroundStyle(.red) }
            }
        }.scrollContentBackground(.hidden).background(PurlTheme.background)
    }
}

@MainActor
extension AppStore {
    func startProject(from pattern: SavedPattern, sizing: PatternSizing, projectID: UUID?) throws -> UUID {
        guard let copy = pattern.copyForProject(sizing: sizing) else { throw PurlError.message("Scan this pattern first.") }
        let id = projectID ?? UUID()
        try changeData { data in
            if projectID == nil {
                var project = KnittingProject(id: id, name: String(pattern.shownTitle.prefix(200)))
                project.icon = pattern.category
                project.counters[0].countsTowardStatistics = true
                project.counters[1].countsTowardStatistics = false
                data.projects.append(project)
            }
            guard let p = data.projects.firstIndex(where: { $0.id == id }) else {
                throw PurlError.message("Project unavailable.")
            }
            data.projects[p].pattern = copy.guide
            data.projects[p].charts = (data.projects[p].charts ?? []) + copy.charts
            data.projects[p].recentUse = Date()
        }
        return id
    }

    /// Keeps the project's checked sections with the pattern, for the next time you knit it.
    func saveGuideToShelf(projectID: UUID) throws {
        guard let project = project(projectID), let guide = project.pattern else { return }
        try changeData { data in
            if data.patterns?.contains(where: { $0.filename == guide.filename }) != true {
                data.patterns = (data.patterns ?? []) + [
                    SavedPattern(title: guide.displayName, category: project.icon ?? .other, filename: guide.filename)
                ]
            }
            if let i = data.patterns?.firstIndex(where: { $0.filename == guide.filename }) {
                data.patterns?[i].keep(guide, charts: project.charts ?? [])
            }
        }
    }

    /// The same PDF, already on the shelf.
    func savedPattern(matching bytes: Data) -> SavedPattern? {
        (data.patterns ?? []).first { pattern in
            guard pattern.isPDF else { return false }
            let url = Self.patternsDirectory.appendingPathComponent(pattern.filename)
            guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size == bytes.count else { return false }
            return (try? Data(contentsOf: url)) == bytes
        }
    }
}
