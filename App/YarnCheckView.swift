import SwiftUI

/// Whether the yarn left will reach the end, judged from the weighings below it.
@MainActor
struct YarnCheckView: View {
    @EnvironmentObject private var store: AppStore
    let projectID: UUID
    @State private var editing: YarnWeighing?
    @State private var editingCounter: RowCounter?

    private var project: KnittingProject? { store.project(projectID) }

    var body: some View {
        List {
            if let project {
                answerSection(project)
                stashSection
                if project.review?.completedAt == nil { goalSection(project) }
                historySection(project)
                notesSection
            }
        }
        .scrollContentBackground(.hidden).background(PurlTheme.background)
        .navigationTitle("Enough yarn?").navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { weighing in
            YarnWeighingEditor(
                projectID: projectID, original: weighing,
                isNew: !(project?.weighings ?? []).contains { $0.id == weighing.id })
        }
        .sheet(item: $editingCounter) { CounterEditor(projectID: projectID, original: $0) }
    }

    private func answerSection(_ project: KnittingProject) -> some View {
        let answer = project.yarnAnswer
        return Section {
            VStack(alignment: .leading, spacing: 8) {
                Label(answer.headline, systemImage: answer.symbol)
                    .font(.faunBold(27, relativeTo: .title2)).foregroundStyle(PurlTheme.ink)
                Text(answer.message()).font(.faun(20, relativeTo: .body))
                if let rate = answer.rateText() {
                    Text(rate).font(.faunBold(18, relativeTo: .subheadline))
                }
                if case .estimate(let estimate) = answer {
                    Text(estimate.spareText()).font(.faun(16, relativeTo: .footnote))
                        .foregroundStyle(.secondary)
                }
            }.padding(.vertical, 6)
            if project.review?.completedAt == nil {
                if let counter = project.weighingCounter {
                    Button {
                        editing = YarnWeighing(
                            grams: 0, counterID: counter.id, rows: project.rowsFinished(on: counter.id) ?? 0)
                    } label: {
                        Label("Weigh my yarn", systemImage: "scalemass").frame(maxWidth: .infinity)
                    }.buttonStyle(PurlPrimaryButtonStyle())
                } else {
                    Text("Add a counter to this project first.").foregroundStyle(.secondary)
                }
            }
        }.listRowBackground(PurlTheme.blush)
    }

    /// Offers the last weight to the stash. Nothing there changes without a tap.
    @ViewBuilder
    private var stashSection: some View {
        if let update = store.data.stashUpdates(for: projectID) {
            let grams = YarnWeighing.number(update.grams, places: 1)
            Section("Update your stash") {
                ForEach(update.yarns) { yarn in
                    VStack(alignment: .leading, spacing: 6) {
                        Text([yarn.name, yarn.colourway].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.faunBold(20, relativeTo: .headline))
                        Text("Your stash says \(YarnWeighing.number(yarn.gramsRemaining, places: 1)) g. You last weighed \(grams) g.")
                            .font(.faun(17, relativeTo: .subheadline)).foregroundStyle(.secondary)
                        Button("Change to \(grams) g", systemImage: "shippingbox") {
                            store.report { try store.changeData { try $0.setStash(yarn.id, grams: update.grams) } }
                        }.buttonStyle(.borderless).frame(minHeight: 44)
                    }.padding(.vertical, 2)
                }
                if update.yarns.count > 1 {
                    note("Change only the yarn that was on the scale.")
                }
            }.listRowBackground(PurlTheme.blush)
        }
    }
    private func note(_ text: String) -> some View {
        Text(text).font(.faun(16, relativeTo: .footnote)).foregroundStyle(.secondary)
    }

    /// The counter last weighed on, unless the guide has since moved on to another.
    private func goalCounter(_ project: KnittingProject) -> RowCounter? {
        if case .movedOn = project.yarnAnswer { return project.weighingCounter }
        return project.counters.first { $0.id == project.weighings?.last?.counterID } ?? project.weighingCounter
    }

    @ViewBuilder
    private func goalSection(_ project: KnittingProject) -> some View {
        if let counter = goalCounter(project), project.rowsLeft(on: counter.id) == nil {
            Section {
                Text("Set how far \(counter.name) needs to go, so there’s something to compare your yarn with.")
                    .font(.faun(18, relativeTo: .subheadline))
                Button("Add a goal", systemImage: "flag") { editingCounter = counter }
            }.listRowBackground(PurlTheme.blush)
        }
    }

    @ViewBuilder
    private func historySection(_ project: KnittingProject) -> some View {
        let weighings: [YarnWeighing] = (project.weighings ?? []).reversed()
        if !weighings.isEmpty {
            Section("Your weighings") {
                ForEach(weighings) { weighing in
                    Button {
                        editing = weighing
                    } label: {
                        weighingRow(weighing, project: project)
                    }.buttonStyle(.plain)
                        .swipeActions {
                            Button("Delete", role: .destructive) {
                                store.report {
                                    try store.changeProject(projectID) { $0.removeWeighing(weighing.id) }
                                }
                            }
                        }
                }
            }.listRowBackground(PurlTheme.blush)
        }
    }

    private func weighingRow(_ weighing: YarnWeighing, project: KnittingProject) -> some View {
        let counter = project.counters.first { $0.id == weighing.counterID }?.name ?? "Deleted counter"
        return HStack {
            VStack(alignment: .leading, spacing: 5) {
                Text("\(YarnWeighing.number(weighing.grams)) g left")
                    .font(.faunBold(21, relativeTo: .headline))
                Text("\(counter) · \(weighing.rows) finished")
                    .font(.faun(18, relativeTo: .subheadline)).foregroundStyle(.secondary)
                Text(weighing.date, format: .dateTime.day().month().year())
                    .font(.faun(15, relativeTo: .caption)).foregroundStyle(.secondary)
                if weighing.addedYarn == true { flag("Added yarn before this", symbol: "plus.circle") }
                if weighing.countReset == true { flag("Counter set back after this", symbol: "arrow.counterclockwise") }
            }
            Spacer()
            Image(systemName: "pencil").foregroundStyle(.secondary).accessibilityHidden(true)
        }.padding(.vertical, 4).contentShape(Rectangle())
    }

    private func flag(_ text: String, symbol: String) -> some View {
        Label(text, systemImage: symbol).font(.faun(15, relativeTo: .caption))
    }

    private var notesSection: some View {
        Section("For a fair answer") {
            Text("Weigh everything you have left for this project, unopened balls too, but not the knitting itself.")
            Text("Using several colours? Follow the one you’re most likely to run out of, and weigh only that yarn each time.")
            Text("If your rows are getting longer, as in a growing shawl, you’ll need more than this suggests.")
            Text("Keep extra for casting off, edgings and sewing up.")
        }.font(.faun(16, relativeTo: .footnote)).foregroundStyle(.secondary)
            .listRowBackground(PurlTheme.blush)
    }
}

extension YarnAnswer {
    var symbol: String {
        guard case .estimate(let estimate) = self else { return "scalemass" }
        switch estimate.verdict {
        case .enough: return "checkmark.circle"
        case .close: return "equal.circle"
        case .short: return "exclamationmark.triangle"
        }
    }
}

@MainActor
private struct YarnWeighingEditor: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let projectID: UUID
    let original: YarnWeighing
    // Kept from when the sheet opened, so saving does not change it on the way out.
    @State private var isNew: Bool
    @State private var grams: String
    @State private var rows: String
    @State private var counterID: UUID
    @State private var addedYarn: Bool
    @State private var confirmDelete = false

    init(projectID: UUID, original: YarnWeighing, isNew: Bool) {
        self.projectID = projectID
        self.original = original
        _isNew = State(initialValue: isNew)
        _grams = State(initialValue: isNew ? "" : YarnWeighing.number(original.grams, grouping: false))
        _rows = State(initialValue: String(original.rows))
        _counterID = State(initialValue: original.counterID)
        _addedYarn = State(initialValue: original.addedYarn == true)
    }

    private var project: KnittingProject? { store.project(projectID) }
    private var counters: [RowCounter] { project?.counters ?? [] }
    private var countsRows: Bool { project?.countsRows(counterID) ?? true }
    private var weight: Double? { YarnWeighing.grams(from: grams) }
    private var rowCount: Int? {
        guard let value = Int(rows), (0...999_999).contains(value) else { return nil }
        return value
    }
    /// The weighing before this one.
    private var previous: YarnWeighing? {
        let all = project?.weighings ?? []
        guard let index = all.firstIndex(where: { $0.id == original.id }) else { return isNew ? all.last : nil }
        return index > 0 ? all[index - 1] : nil
    }
    /// What the stash says is left, when exactly one yarn there is for this project.
    private var stashGrams: Double? {
        let linked = (store.data.yarns ?? []).filter { $0.projectID == projectID }
        guard isNew, linked.count == 1, let grams = linked.first?.gramsRemaining,
            grams > 0, grams <= YarnWeighing.mostGrams
        else { return nil }
        return grams
    }

    var body: some View {
        NavigationStack {
            Form {
                weightSection
                countSection
                if previous != nil { addedSection }
                if !isNew {
                    Section { Button("Delete weighing", role: .destructive) { confirmDelete = true } }
                }
            }.scrollContentBackground(.hidden).background(PurlTheme.background)
            .navigationTitle(isNew ? "Weigh my yarn" : "Edit weighing").navigationBarTitleDisplayMode(.inline)
            .onChange(of: counterID) { _, id in
                if isNew { rows = String(project?.rowsFinished(on: id) ?? 0) }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.disabled(weight == nil || rowCount == nil)
                }
            }
            .confirmationDialog("Delete this weighing?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    store.report {
                        try store.changeProject(projectID) { $0.removeWeighing(original.id) }
                        dismiss()
                    }
                }
            }
        }
    }

    private var weightSection: some View {
        Section("On the scale") {
            numberRow("Grams left", text: $grams, keyboard: .decimalPad)
            if let stashGrams {
                Button("Use \(YarnWeighing.number(stashGrams)) g from your stash", systemImage: "shippingbox") {
                    grams = YarnWeighing.number(stashGrams, grouping: false)
                }
            }
            note("Weigh all the yarn left for this project. Your stash stays as it is until you choose to update it.")
        }
    }

    private var countSection: some View {
        Section("Knitted so far") {
            if counters.count > 1 || !counters.contains(where: { $0.id == counterID }) {
                Picker("Counter", selection: $counterID) {
                    ForEach(counters) { Text($0.name).tag($0.id) }
                    if !counters.contains(where: { $0.id == counterID }) { Text("Deleted counter").tag(counterID) }
                }
            }
            numberRow(countsRows ? "Rows finished" : "Count", text: $rows, keyboard: .numberPad)
            note("Filled in from your counter. Weigh at the end of a row, and leave out the row you’re about to start.")
        }
    }

    private var addedSection: some View {
        Section {
            Toggle("I’ve added yarn since the last weighing", isOn: $addedYarn)
            if !addedYarn, let weight, let previous, weight > previous.grams {
                note("This is more than last time, so it will count as added yarn.")
            } else {
                note("Turn this on if you’ve bought or found another ball. The weighing becomes a new starting point.")
            }
        }
    }

    /// LabeledContent would make VoiceOver read the label twice.
    private func numberRow(_ label: String, text: Binding<String>, keyboard: UIKeyboardType) -> some View {
        HStack {
            Text(label).accessibilityHidden(true)
            TextField("0", text: text).keyboardType(keyboard).multilineTextAlignment(.trailing).accessibilityLabel(label)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.faun(16, relativeTo: .footnote)).foregroundStyle(.secondary)
    }

    private func save() {
        guard let weight, let rowCount else { return }
        var weighing = original
        if isNew { weighing.date = Date() }
        weighing.grams = weight
        weighing.rows = rowCount
        weighing.counterID = counterID
        weighing.addedYarn = addedYarn ? true : nil
        store.report {
            try store.changeProject(projectID) { $0.saveWeighing(weighing) }
            dismiss()
        }
    }
}
