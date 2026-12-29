import SwiftUI
import UIKit

@MainActor
struct ProjectView: View {
    @EnvironmentObject private var store: AppStore
    let projectID: UUID
    @State private var editingCounter: RowCounter?
    @State private var editingProject = false
    @State private var managingCounters = false
    @State private var showingLive = false
    @State private var liveStatus: String?
    @State private var importPattern = false
    @State private var editSession: KnittingSession?
    @State private var shareProject = false

    var body: some View {
        Group {
            if let project = store.project(projectID) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        projectHeader(project)
                        countingSection(project)
                        lockScreenCard(project)
                        projectResources(project)
                        otherCounters(project)
                    }.padding(18)
                }
                .background(PurlTheme.background)
                .navigationTitle(project.name).navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        projectMenu(project)
                    }
                }
            } else {
                ContentUnavailableView("Project not found", systemImage: "folder")
            }
        }
        .sheet(isPresented: $importPattern) { PatternSetup(projectID: projectID) }
        .sheet(item: $editSession) { SessionEditor(original: $0) }
        .sheet(isPresented: $shareProject) { StoryStudio(projectID: projectID) }
        .sheet(item: $editingCounter) { CounterEditor(projectID: projectID, original: $0) }
        .sheet(isPresented: $editingProject) {
            if let project = store.project(projectID) { ProjectEditor(project: project) }
        }
        .sheet(isPresented: $managingCounters) { CounterOrderView(projectID: projectID) }
    }

    @ViewBuilder
    private func projectMenu(_ project: KnittingProject) -> some View {
        Menu {
            Button("Project details & timer", systemImage: "pencil") { editingProject = true }
            if let counter = project.guideCounter, project.review?.completedAt == nil {
                Button("Edit row counter", systemImage: "number") { editingCounter = counter }
            }
            Button("Reorder counters", systemImage: "list.bullet") { managingCounters = true }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
    }

    @ViewBuilder
    private func projectHeader(_ project: KnittingProject) -> some View {
        if project.pattern?.active != nil {
            KnittingDesk(projectID: projectID)
        } else {
            ProjectCover(project: project)
        }
        if project.pattern == nil {
            Button {
                importPattern = true
            } label: {
                Label("Scan a PDF or photo", systemImage: "doc.viewfinder").frame(maxWidth: .infinity)
            }.buttonStyle(PurlPrimaryButtonStyle())
        }
        HStack {
            NavigationLink {
                CastOnView(projectID: projectID)
            } label: {
                Label("Cast on", systemImage: "plus.circle")
            }
            Spacer()
            Button("Story", systemImage: "square.and.arrow.up") { shareProject = true }
            Spacer()
            NavigationLink {
                ActivityView(projectID: projectID)
            } label: {
                Label("Stats", systemImage: "chart.bar")
            }
        }.font(.faunBold(18, relativeTo: .subheadline)).padding(.horizontal, 6)
    }

    @ViewBuilder
    private func countingSection(_ project: KnittingProject) -> some View {
        if project.showingGuideCounter {
            EmptyView()
        } else if let counter = project.selectedCounter {
            mainCounter(counter, project: project).overlay { FaunLace() }
                .disabled(project.review?.completedAt != nil)
        } else {
            Button("Add your first counter", systemImage: "plus") {
                editingCounter = RowCounter(name: "Rows")
            }.buttonStyle(PurlPrimaryButtonStyle())
            timerCard(project).disabled(project.review?.completedAt != nil)
        }
        if project.pattern?.active == nil, let session = store.data.latestSession(for: projectID) {
            Button {
                editSession = session
            } label: {
                SessionLabel(session: session)
            }.buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func lockScreenCard(_ project: KnittingProject) -> some View {
        PurlCard {
            VStack(alignment: .leading, spacing: 12) {
                if let linked = project.guideCounter {
                    Toggle(
                        "Link \(linked.name) to guide",
                        isOn: Binding(
                            get: { project.linkRowsToGuide ?? true },
                            set: { enabled in
                                store.report {
                                    try store.changeProject(projectID) {
                                        $0.linkRowsToGuide = enabled
                                        if enabled { $0.selectedCounterID = linked.id }
                                    }
                                }
                            }
                        ))
                    Text(
                        "When linked, the + and − buttons for this counter also move your current guide row, including on the Lock Screen. Finish sections inside the guide."
                    ).font(.faun(15, relativeTo: .caption))
                }
                Label("Keep knitting from the Lock Screen", systemImage: "lock.iphone").font(.faunBold(21, relativeTo: .headline))
                Text(
                    "The linked number and instruction show the current row. Use the arrows to switch counters."
                )
                .font(.faun(16, relativeTo: .footnote)).foregroundStyle(.secondary)
                Button {
                    showingLive = true
                    Task { @MainActor in
                        do {
                            if project.linkRowsToGuide != false, let id = project.guideCounter?.id {
                                try store.changeProject(projectID) { $0.chooseCounter(id) }
                            }
                            try await LiveActivityController.shared.show(projectID: projectID)
                            liveStatus =
                                "Ready. Lock your iPhone and wake the screen to see your knitting controls."
                        } catch { store.errorMessage = error.localizedDescription }
                        showingLive = false
                    }
                } label: {
                    Label(
                        showingLive ? "Preparing…" : "Show / restart Lock Screen",
                        systemImage: "lock.rectangle"
                    )
                    .frame(maxWidth: .infinity)
                }.buttonStyle(PurlPrimaryButtonStyle()).disabled(showingLive || project.review?.completedAt != nil)
                Button("Hide Lock Screen controls") {
                    Task {
                        await LiveActivityController.shared.hideAll()
                        liveStatus = "Controls hidden. Your timer is unchanged."
                    }
                }.font(.faun(16, relativeTo: .footnote))
                if let liveStatus { Text(liveStatus).font(.faun(16, relativeTo: .footnote)).foregroundStyle(PurlTheme.rose) }
                Text(
                    "iOS limits a Live Activity to about 8 hours. Return here to show a new one. Your saved counts and timer remain available."
                )
                .font(.faun(15, relativeTo: .caption)).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func projectResources(_ project: KnittingProject) -> some View {
        if project.pattern?.active != nil { ProjectCover(project: project) }
        NavigationLink {
            PatternView(projectID: projectID)
        } label: {
            PurlCard {
                HStack {
                    Image(systemName: "doc.text").font(.faun(27, relativeTo: .title2))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(project.pattern == nil ? "Bring your pattern" : "Pattern & step guide")
                            .font(.faunBold(21, relativeTo: .headline))
                        Text(
                            project.pattern?.displayName
                                ?? "Scan a PDF or photo for sections and charts"
                        )
                        .font(.faun(15, relativeTo: .caption)).foregroundStyle(.secondary).lineLimit(2)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.faun(15, relativeTo: .caption))
                }
            }
        }.buttonStyle(.plain)
        NavigationLink {
            ChartListView(projectID: projectID)
        } label: {
            PurlCard {
                Label(
                    "Chart studio · \(counted((project.charts ?? []).count, "chart"))",
                    systemImage: "square.grid.3x3"
                ).font(.faunBold(21, relativeTo: .headline))
            }
        }.buttonStyle(.plain)
        yarnCheckLink(project)
        NavigationLink {
            CalculatorView(projectID: projectID)
        } label: {
            PurlCard {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Knitting calculator", systemImage: "ruler").font(.faunBold(21, relativeTo: .headline))
                    Text("Match your gauge, or increase and decrease evenly").font(.faun(15, relativeTo: .caption))
                        .foregroundStyle(.secondary)
                }
            }
        }.buttonStyle(.plain)
        NavigationLink {
            ProjectReviewView(project: project)
        } label: {
            PurlCard {
                VStack(alignment: .leading, spacing: 6) {
                    Label(
                        (project.review == nil || project.review?.completionOnly == true) ? "Rate this project" : "Your project reflections",
                        systemImage: "heart"
                    ).font(.faunBold(21, relativeTo: .headline))
                    if let review = project.review, review.completionOnly != true {
                        Text(
                            "Enjoyment \(review.rating)/5 · Difficulty \(review.difficulty)/5 · Make again: \(review.makeAgain.rawValue)"
                        ).font(.faun(15, relativeTo: .caption)).foregroundStyle(.secondary)
                    } else {
                        Text("How did it feel to knit? Would you make it again?").font(.faun(15, relativeTo: .caption))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }.buttonStyle(.plain)
        if !project.notes.isEmpty {
            PurlCard {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Project notes").font(.faunBold(21, relativeTo: .headline))
                    Text(project.notes).font(.faun(18, relativeTo: .subheadline)).textSelection(.enabled)
                }
            }
        }
    }

    private func yarnCheckLink(_ project: KnittingProject) -> some View {
        NavigationLink {
            YarnCheckView(projectID: projectID)
        } label: {
            PurlCard {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Do I have enough yarn?", systemImage: "scalemass")
                        .font(.faunBold(21, relativeTo: .headline))
                    Text(project.yarnAnswer.headline).font(.faun(15, relativeTo: .caption))
                        .foregroundStyle(.secondary)
                }
            }
        }.buttonStyle(.plain)
    }

    @ViewBuilder
    private func otherCounters(_ project: KnittingProject) -> some View {
        let selectedID = project.selectedCounter?.id
        let remaining: [RowCounter] = project.counters.filter { $0.id != selectedID }
        let nextNumber: Int = project.counters.count + 1
        let newName: String = "Counter \(nextNumber)"
        PurlCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Other counters").font(.faunBold(21, relativeTo: .headline))
                    Spacer()
                    Button("Add", systemImage: "plus") {
                        editingCounter = RowCounter(name: newName)
                    }
                }
                ForEach(remaining) { counter in
                    counterRow(counter)
                    Divider()
                }
                Text(
                    "Tap a counter to bring it to the centre. Switching counters keeps the same project timer running."
                ).font(.faun(15, relativeTo: .caption)).foregroundStyle(.secondary)
            }
        }.disabled(project.review?.completedAt != nil)
    }

    private func counterRow(_ counter: RowCounter) -> some View {
        HStack {
            Button {
                store.report {
                    try store.changeProject(projectID) { $0.chooseCounter(counter.id) }
                }
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(counter.name)
                        CounterLastTapView(tap: counter.lastTap)
                    }
                    Spacer()
                    Text("\(counter.value)").font(.title2.monospacedDigit())
                    Image(systemName: "arrow.up.circle")
                }
            }.buttonStyle(.plain).accessibilityLabel(
                "Make \(counter.name) the main counter"
            ).accessibilityValue("\(counter.value)")
            Button {
                editingCounter = counter
            } label: {
                Image(systemName: "ellipsis.circle").frame(width: 44, height: 44)
            }.accessibilityLabel("Edit \(counter.name)")
        }
    }

    private func mainCounter(_ counter: RowCounter, project: KnittingProject) -> some View {
        PurlCard {
            VStack(spacing: 12) {
                HStack {
                    Spacer()
                    Text(counter.name).font(.faunBold(27, relativeTo: .title2)).fontDesign(.rounded)
                    Spacer()
                    Button {
                        editingCounter = counter
                    } label: {
                        Image(systemName: "ellipsis.circle").frame(width: 36, height: 36)
                    }.accessibilityLabel("Edit \(counter.name)")
                }
                HStack(spacing: 20) {
                    Button {
                        store.report { try store.count(projectID: projectID, counterID: counter.id, delta: -1) }
                    } label: {
                        Image(systemName: "minus").font(.faun(27, relativeTo: .title2)).frame(width: 48, height: 48)
                    }.buttonStyle(.bordered).disabled(counter.value == 0).accessibilityLabel("Decrease \(counter.name)")
                    Text("\(counter.value)").font(.system(size: 80, weight: .medium, design: .rounded))
                        .monospacedDigit().minimumScaleFactor(0.4).lineLimit(1).frame(maxWidth: .infinity)
                        .contentTransition(.numericText())
                    Button {
                        store.report { try store.count(projectID: projectID, counterID: counter.id, delta: 1) }
                        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                    } label: {
                        Image(systemName: "plus").font(.faun(32, relativeTo: .title)).frame(width: 48, height: 48)
                    }.buttonStyle(PurlPrimaryButtonStyle()).disabled(counter.value >= 999_999)
                        .accessibilityLabel("Increase \(counter.name)")
                }
                if let line = project.liveRow {
                    Text(line).font(.faunBold(21)).multilineTextAlignment(.center)
                }
                CounterLastTapView(tap: counter.lastTap)
                if let goal = counter.goal {
                    ProgressView(value: Double(min(counter.value, goal)), total: Double(goal))
                        .accessibilityLabel("\(counter.name) progress")
                    Text("\(counter.value) of \(goal)").font(.faun(15, relativeTo: .caption))
                    if let left = store.data.timeLeft(projectID: projectID, counterID: counter.id) {
                        Text("\(left.text) at your pace").font(.faunBold(18, relativeTo: .subheadline))
                            .multilineTextAlignment(.center)
                            .accessibilityLabel("\(left.spoken) at your pace")
                    }
                }
                NavigationLink {
                    RowNotesView(projectID: projectID, counterID: counter.id)
                } label: {
                    Label("Row reminders · \((counter.rowNotes ?? []).count)", systemImage: "note.text").font(.faun(15, relativeTo: .caption))
                }
                Divider()
                if let start = project.clock.startedAt {
                    HStack {
                        Text("This session")
                        Spacer()
                        Text(start, style: .timer).monospacedDigit()
                    }.font(.faunBold(18, relativeTo: .subheadline))
                }
                Text("TOTAL PROJECT TIME · ALL COUNTERS").font(.faunBold(14, relativeTo: .caption2)).foregroundStyle(.secondary)
                HStack {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text(KnittingClock.formatted(project.clock.elapsed(at: context.date))).font(
                            .title2.monospacedDigit()
                        ).minimumScaleFactor(0.6).lineLimit(1)
                    }
                    Spacer()
                    Button {
                        store.report { try store.setTimer(projectID: projectID, running: !project.clock.isRunning) }
                    } label: {
                        Label(
                            project.clock.isRunning ? "Pause" : "Resume",
                            systemImage: project.clock.isRunning ? "pause.fill" : "play.fill")
                    }.buttonStyle(PurlPrimaryButtonStyle())
                }
            }
        }
    }

    private func timerCard(_ project: KnittingProject) -> some View {
        PurlCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label("Time with your project", systemImage: "timer").font(.faunBold(18, relativeTo: .subheadline))
                    Spacer()
                    Text(project.clock.isRunning ? "KNITTING" : "PAUSED").font(.faunBold(14, relativeTo: .caption2)).foregroundStyle(
                        PurlTheme.rose)
                }
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(KnittingClock.formatted(project.clock.elapsed(at: context.date)))
                        .font(.system(size: 42, weight: .light, design: .rounded)).monospacedDigit()
                        .minimumScaleFactor(0.6).lineLimit(1)
                        .accessibilityLabel(
                            "Total knitting time \(KnittingClock.formatted(project.clock.elapsed(at: context.date)))")
                }
                Button {
                    store.report { try store.setTimer(projectID: projectID, running: !project.clock.isRunning) }
                    UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                } label: {
                    Label(
                        project.clock.isRunning ? "Pause timer" : "Start / resume timer",
                        systemImage: project.clock.isRunning ? "pause.fill" : "play.fill"
                    )
                    .frame(maxWidth: .infinity)
                }.buttonStyle(PurlPrimaryButtonStyle()).controlSize(.large)
                Text("Pause when you take a break. Starting another project's timer pauses this one.")
                    .font(.faun(15, relativeTo: .caption)).foregroundStyle(.secondary)
            }
        }
    }

}

@MainActor
struct CounterEditor: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let projectID: UUID
    let original: RowCounter
    @State private var name: String
    @State private var value: String
    @State private var goal: String
    @State private var confirmDelete = false
    @State private var includeRows = false

    init(projectID: UUID, original: RowCounter) {
        self.projectID = projectID
        self.original = original
        _name = State(initialValue: original.name)
        _value = State(initialValue: String(original.value))
        _goal = State(initialValue: original.goal.map(String.init) ?? "")
    }

    private var exists: Bool { store.project(projectID)?.counters.contains { $0.id == original.id } ?? false }
    private var valid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && Int(value).map { (0...999_999).contains($0) } == true
            && (goal.isEmpty || Int(goal).map { (1...999_999).contains($0) } == true)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Counter") {
                    TextField("Name", text: $name)
                    LabeledContent("Current count") {
                        TextField("0", text: $value).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                    }
                    LabeledContent("Optional goal") {
                        TextField("None", text: $goal).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                    }
                }
                Section {
                    Toggle("Include in weekly rows", isOn: $includeRows)
                    Text(
                        "Enable for counters that count actual rows. Leave repeat or stitch counters off to avoid double-counting."
                    ).font(.faun(16, relativeTo: .footnote)).foregroundStyle(.secondary)
                }
                Section {
                    Text("Set the current count to 0 to reset this counter. Counts can be 0–999,999.").font(.faun(16, relativeTo: .footnote))
                        .foregroundStyle(.secondary)
                }
                if exists {
                    Section { Button("Delete counter", role: .destructive) { confirmDelete = true } }
                }
            }.scrollContentBackground(.hidden).background(PurlTheme.background)
            .navigationTitle(exists ? "Edit counter" : "Add counter").navigationBarTitleDisplayMode(.inline)
            .onAppear {
                includeRows =
                    original.countsTowardStatistics
                    ?? ((store.project(projectID)?.counters.first?.id ?? original.id) == original.id)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        store.report {
                            var updated = original
                            updated.name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
                            updated.value = Int(value) ?? 0
                            updated.goal = Int(goal)
                            updated.countsTowardStatistics = includeRows
                            try store.changeProject(projectID) { project in
                                if let index = project.counters.firstIndex(where: { $0.id == original.id }) {
                                    updated.rowNotes = project.counters[index].rowNotes
                                    updated.lastTap = project.counters[index].lastTap
                                    project.counters[index] = updated
                                } else {
                                    project.counters.append(updated)
                                }
                            }
                            dismiss()
                        }
                    }.disabled(!valid)
                }
            }
            .confirmationDialog(
                "Delete this counter and its count?", isPresented: $confirmDelete, titleVisibility: .visible
            ) {
                Button("Delete", role: .destructive) {
                    store.report {
                        try store.changeProject(projectID) { project in
                            project.counters.removeAll { $0.id == original.id }
                            if project.selectedCounterID == original.id {
                                project.selectedCounterID = project.counters.first?.id
                            }
                        }
                        dismiss()
                    }
                }
            }
        }
    }
}

@MainActor
private struct CounterOrderView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let projectID: UUID
    var body: some View {
        NavigationStack {
            List {
                ForEach(store.project(projectID)?.counters ?? []) { Text($0.name) }
                    .onMove { source, destination in
                        store.report {
                            try store.changeProject(projectID) {
                                $0.counters.move(fromOffsets: source, toOffset: destination)
                            }
                        }
                    }
            }.scrollContentBackground(.hidden).background(PurlTheme.background)
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Reorder counters").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

@MainActor
private struct ProjectEditor: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let project: KnittingProject
    @State private var name: String
    @State private var notes: String
    @State private var hours = "0"
    @State private var minutes = "0"
    @State private var confirmTime = false

    init(project: KnittingProject) {
        self.project = project
        _name = State(initialValue: project.name)
        _notes = State(initialValue: project.notes)
        let elapsed = Int(project.clock.elapsed())
        _hours = State(initialValue: String(elapsed / 3600))
        _minutes = State(initialValue: String((elapsed / 60) % 60))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Project name") { TextField("Name", text: $name) }
                Section("Notes · yarn, needles, size") { TextEditor(text: $notes).frame(minHeight: 120) }
                Section(
                    header: Text("Correct the timer"),
                    footer: Text(
                        "This overrides the project total and pauses the timer. To correct a forgotten pause in both your project and statistics, edit Last session instead."
                    )
                ) {
                    LabeledContent("Hours") {
                        TextField("0", text: $hours).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                    }
                    LabeledContent("Minutes") {
                        TextField("0", text: $minutes).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                    }
                    Button("Replace saved time…") { confirmTime = true }
                        .disabled(
                            Int(hours).map { (0...87_659).contains($0) } != true
                                || Int(minutes).map { (0...59).contains($0) } != true)
                }
            }.scrollContentBackground(.hidden).background(PurlTheme.background)
            .navigationTitle("Project details").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        store.report {
                            try store.changeProject(project.id) {
                                $0.name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
                                $0.notes = notes
                            }
                            dismiss()
                        }
                    }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .confirmationDialog(
                "Replace total knitting time with \(counted(Int(hours) ?? 0, "hour")) and \(counted(Int(minutes) ?? 0, "minute"))?", isPresented: $confirmTime,
                titleVisibility: .visible
            ) {
                Button("Replace time and pause", role: .destructive) {
                    store.report {
                        try store.changeProject(project.id) {
                            $0.clock.accumulated = Double((Int(hours) ?? 0) * 3600 + (Int(minutes) ?? 0) * 60)
                            $0.clock.startedAt = nil
                        }
                    }
                }
            }
        }
    }
}

/// Refreshes while visible; elapsed time continues even when the project timer is paused.
private struct CounterLastTapView: View {
    let tap: CounterTap?

    var body: some View {
        Group {
            if let tap {
                TimelineView(.periodic(from: tap.date, by: 60)) { context in
                    Text(tap.label(at: context.date))
                }.id(tap.date)
            } else {
                Text("No counter taps recorded yet")
            }
        }
        .font(.faun(15, relativeTo: .caption))
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.leading)
    }
}
