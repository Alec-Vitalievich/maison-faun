import SwiftUI

@MainActor
struct SectionEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: GuideStep
    @State private var kind: Int
    @State private var target: String
    @State private var goal: String
    private let original: GuideStep
    let charts: [KnittingChart]
    let pageCount: Int
    var save: (GuideStep) -> Void

    init(original: GuideStep, charts: [KnittingChart], pageCount: Int, save: @escaping (GuideStep) -> Void) {
        self.original = original
        self.charts = charts
        self.pageCount = pageCount
        self.save = save
        _draft = State(initialValue: original)
        _kind = State(initialValue: original.castOn != nil ? 1 : original.chartID != nil ? 2 : 0)
        _target = State(initialValue: original.castOn?.target.map(String.init) ?? "")
        _goal = State(initialValue: original.rowGoal.map(String.init) ?? "")
    }
    private var valid: Bool {
        guard !draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        if kind == 2 { return charts.contains(where: { $0.id == draft.chartID }) }
        let input = kind == 1 ? target : goal
        return input.isEmpty || (1...999_999).contains(Int(input) ?? 0)
    }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Section name", text: $draft.title, axis: .vertical)
                    Picker("Type", selection: $kind) {
                        Text("Written").tag(0)
                        Text("Cast on").tag(1)
                        Text("Chart").tag(2)
                    }.pickerStyle(.segmented)
                    Stepper("Source page \(draft.pageNumber)", value: $draft.pageNumber, in: 1...max(1, pageCount))
                }
                if kind == 2 {
                    Section("Chart to show") {
                        Picker("Chart", selection: $draft.chartID) {
                            Text("Choose…").tag(UUID?.none)
                            ForEach(charts) { chart in Text(chart.name).tag(Optional(chart.id)) }
                        }
                        if draft.openEnded != true {
                            Stepper(
                                "Repeats  ·  \(draft.chartPasses ?? 1)",
                                value: Binding(get: { draft.chartPasses ?? 1 }, set: { draft.chartPasses = $0 }),
                                in: 1...999)
                        }
                        Toggle(
                            "Repeat until I finish the section",
                            isOn: Binding(get: { draft.openEnded == true }, set: { draft.openEnded = $0 ? true : nil }))
                        if charts.isEmpty { Text("Add a chart first, or choose Written for now.") }
                    }
                } else if kind == 1 {
                    Section("Stitches for my size") {
                        TextField("Optional target", text: $target).keyboardType(.numberPad)
                    }
                } else {
                    Section("Rows in this section") {
                        TextField("Leave blank for length-based instructions", text: $goal).keyboardType(.numberPad)
                    }
                }
                Section("Pattern wording · all sizes") {
                    TextEditor(text: $draft.instruction).frame(minHeight: 175)
                    Text("Keep each size in the printed order, for example 80 (84, 88) sts. The guide filters the wording after you save.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }.scrollContentBackground(.hidden).background(PurlTheme.background)
                .navigationTitle("Edit section").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            draft.castOn =
                                kind == 1 ? CastOn(count: draft.castOn?.count ?? 0, target: Int(target)) : nil
                            if kind != 2 {
                                draft.chartID = nil
                                draft.chartPasses = nil
                            }
                            if kind != 2 { draft.openEnded = nil }
                            draft.rowGoal = kind == 0 ? Int(goal) : nil
                            if kind != 0 {
                                draft.rowRepeat = nil
                            } else if draft.instruction != original.instruction {
                                draft.rowRepeat = WorkWording.rowRepeat(draft.instruction)?.rows
                            }
                            save(draft)
                            dismiss()
                        }.disabled(!valid)
                    }
                }
        }
    }
}

@MainActor
struct CastOnCard: View {
    let value: CastOn
    var suggestedTarget: Int? = nil
    private var target: Int? { value.target ?? suggestedTarget }
    var update: (CastOn) -> Void
    @State private var edit = false
    @State private var field = ""
    @State private var reset = false

    var body: some View {
        PurlCard {
            VStack(spacing: 12) {
                HStack {
                    Label("Cast on", systemImage: "plus.circle").font(.faunBold(21, relativeTo: .headline))
                    Spacer()
                    Button(target.map { "\($0) sts   ✎" } ?? "Set target") {
                        field = value.target.map(String.init) ?? ""
                        edit = true
                    }.font(.faunBold(18, relativeTo: .subheadline))
                }
                Text("\(value.count)").font(.system(size: 68, weight: .semibold, design: .rounded))
                    .monospacedDigit().contentTransition(.numericText()).minimumScaleFactor(0.5).lineLimit(1)
                if let suggestedTarget, let manual = value.target, suggestedTarget != manual {
                    Text("Manual target \(manual) · pattern suggests \(suggestedTarget). Clear the target to use the pattern.")
                        .font(.footnote)
                }
                if let target = self.target {
                    ProgressView(value: Double(min(value.count, target)), total: Double(target)).tint(PurlTheme.thread)
                        .accessibilityLabel("Cast-on progress")
                    Text(
                        value.count == target
                            ? "Target reached"
                            : value.count < target
                                ? "\(target-value.count) \(target-value.count == 1 ? "stitch" : "stitches") left" : "\(value.count-target) over target"
                    ).font(.faunBold(18, relativeTo: .subheadline))
                }
                ForEach([1, -1], id: \.self) { sign in
                    HStack(spacing: 12) {
                        ForEach([1, 5, 10], id: \.self) { amount in
                            Button {
                                var next = value
                                next.add(sign * amount)
                                update(next)
                                UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                            } label: {
                                Text((sign > 0 ? "+" : "−") + String(amount)).font(.faunBold(24, relativeTo: .title3))
                                    .frame(maxWidth: .infinity, minHeight: 48)
                                    .foregroundStyle(PurlTheme.onSoft)
                                    .background(
                                        sign > 0 ? PurlTheme.babyPink : PurlTheme.faint, in: Capsule())
                            }.buttonStyle(.plain).disabled(sign < 0 && value.count == 0)
                        }
                    }
                }
                Button("Reset stitches") { reset = true }.font(.faun(16, relativeTo: .footnote)).disabled(value.count == 0)
            }
        }
        .overlay { FaunLace() }
        .alert("Cast-on target", isPresented: $edit) {
            TextField("Stitches", text: $field).keyboardType(.numberPad)
            Button("Save") { update(CastOn(count: value.count, target: Int(field))) }
                .disabled(!field.isEmpty && !(1...999_999).contains(Int(field) ?? 0))
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(suggestedTarget.map { "Leave blank to use the pattern target of \($0)." } ?? "Leave blank for an open count.")
        }
        .confirmationDialog("Reset the cast-on count?", isPresented: $reset, titleVisibility: .visible) {
            Button("Reset", role: .destructive) { update(CastOn(target: value.target)) }
        }
    }
}

@MainActor
struct CastOnView: View {
    @EnvironmentObject private var store: AppStore
    let projectID: UUID
    var body: some View {
        ScrollView {
            if let project = store.project(projectID) {
                VStack(spacing: 16) {
                    Text(project.name).balletHeading(31, relativeTo: .title2)
                    CastOnCard(value: project.castOn ?? CastOn()) { next in
                        store.report {
                            try store.changeProject(projectID) {
                                $0.castOn = next
                                $0.recentUse = Date()
                            }
                        }
                    }.disabled(project.review?.completedAt != nil)
                    Text(
                        "This quick counter keeps stitches separate from rows. Your guide also saves a count for each cast-on section."
                    ).font(.faun(16, relativeTo: .footnote)).foregroundStyle(.secondary)
                }.padding()
            }
        }.background(PurlTheme.background).navigationTitle("Cast on").navigationBarTitleDisplayMode(.inline)
    }
}
