import SwiftUI

/// Gauge sums and even shaping, for a project or on their own.
@MainActor
struct CalculatorView: View {
    @EnvironmentObject private var store: AppStore
    let projectID: UUID?
    private enum Tool: String, CaseIterable {
        case gauge = "Gauge"
        case even = "Shape evenly"
    }
    @State private var tool = Tool.gauge
    @State private var loaded = false
    @State private var stitches = ""
    @State private var rows = ""
    @AppStorage("calculatorInches") private var inches = false
    @State private var width = ""
    @State private var length = ""
    @State private var multiple = ""
    @State private var plus = ""
    @State private var patternStitches = ""
    @State private var patternCount = ""
    @State private var now = ""
    @State private var after = ""
    @State private var round = false
    @FocusState private var typing: Bool

    private var project: KnittingProject? { projectID.flatMap { store.project($0) } }
    private var gauge: KnittingGauge? {
        guard let sts = YarnWeighing.amount(from: stitches) else { return nil }
        let empty = rows.trimmingCharacters(in: .whitespaces).isEmpty
        let count = YarnWeighing.amount(from: rows)
        guard empty || count != nil else { return nil }
        let gauge = KnittingGauge(stitches: sts, rows: count)
        return gauge.isValid ? gauge : nil
    }
    private func centimetres(_ text: String) -> Double? {
        YarnWeighing.amount(from: text).flatMap { $0 > 0 ? $0 * (inches ? 2.54 : 1) : nil }
    }
    private func size(_ centimetres: Double) -> String {
        YarnWeighing.number(centimetres / (inches ? 2.54 : 1), places: 1) + (inches ? " in" : " cm")
    }

    var body: some View {
        Form {
            Picker("Tool", selection: $tool) {
                ForEach(Tool.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented).listRowBackground(Color.clear)
            switch tool {
            case .gauge:
                gaugeSection
                if let gauge {
                    sizeSection(gauge)
                    patternSection(gauge)
                }
            case .even: evenSection
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .scrollContentBackground(.hidden).background(PurlTheme.background)
        .navigationTitle("Knitting calculator").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { typing = false }
            }
        }
        .onAppear(perform: load)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let mine = project?.gauge {
            stitches = YarnWeighing.number(mine.stitches, grouping: false)
            rows = mine.rows.map { YarnWeighing.number($0, grouping: false) } ?? ""
        }
        let pages = (project?.pattern?.pages ?? []).map(\.text).joined(separator: "\n")
        if let printed = KnittingGauge.printed(in: pages) {
            patternStitches = YarnWeighing.number(printed.stitches, grouping: false)
        }
    }

    private var gaugeSection: some View {
        Section {
            number("Stitches", text: $stitches, hint: "22")
            number("Rows (optional)", text: $rows, hint: "30")
            if let project, let gauge {
                if project.gauge == gauge {
                    Label("Saved with \(project.name)", systemImage: "checkmark").foregroundStyle(.secondary)
                } else {
                    Button("Save with \(project.name)", systemImage: "square.and.arrow.down") {
                        typing = false
                        store.report { try store.changeProject(project.id) { $0.gauge = gauge } }
                    }
                }
            }
        } header: {
            Text("My gauge over 10 cm (4 in)")
        } footer: {
            Text("Knit a swatch, wash it as you’ll wash the finished piece, then count the stitches and rows in 10 cm.")
                .font(.faun(16, relativeTo: .footnote))
        }
    }

    private func sizeSection(_ gauge: KnittingGauge) -> some View {
        Section("Knit to a size") {
            Picker("Measure in", selection: $inches) {
                Text("cm").tag(false)
                Text("inches").tag(true)
            }
            number("Width", text: $width, hint: "0")
            number("Stitch pattern: multiple of", text: $multiple, hint: "1", whole: true)
            number("plus", text: $plus, hint: "0", whole: true)
            if let wanted = centimetres(width),
                let count = gauge.castOn(centimetres: wanted, multiple: Int(multiple) ?? 1, plus: Int(plus) ?? 0)
            {
                answer(counted(count, "stitch", many: "stitches"), "That measures \(size(gauge.centimetres(stitches: count))) wide.")
            }
            number("Length", text: $length, hint: "0")
            if let wanted = centimetres(length) {
                if let count = gauge.rowCount(centimetres: wanted) {
                    answer(counted(count, "row"), "For a length of \(size(wanted)).")
                } else if gauge.rows == nil {
                    note("Add your rows over 10 cm above to work this out.")
                }
            }
        }
    }

    private func patternSection(_ mine: KnittingGauge) -> some View {
        Section {
            number("Pattern’s stitches over 10 cm", text: $patternStitches, hint: "0")
            number("Pattern’s stitch count", text: $patternCount, hint: "0", whole: true)
            if let theirs = YarnWeighing.amount(from: patternStitches).map({ KnittingGauge(stitches: $0) }), theirs.isValid {
                if let count = Int(patternCount), (1...9_999).contains(count) {
                    let meant = theirs.centimetres(stitches: count)
                    if let match = mine.castOn(centimetres: meant) {
                        answer(
                            counted(match, "stitch", many: "stitches") + " for the same width",
                            "The pattern means \(size(meant)). Its \(count) stitches would measure \(size(mine.centimetres(stitches: count))) at your gauge.")
                    }
                } else if theirs.stitches == mine.stitches {
                    note("Your gauge matches the pattern.")
                } else {
                    note(
                        mine.stitches > theirs.stitches
                            ? "You have more stitches than the pattern, so your piece would be smaller. Try a larger needle."
                            : "You have fewer stitches than the pattern, so your piece would be larger. Try a smaller needle.")
                }
            }
        } header: {
            Text("Compare with a pattern")
        } footer: {
            Text("Round to fit the pattern’s stitch repeat before you cast on.").font(.faun(16, relativeTo: .footnote))
        }
    }

    private var evenSection: some View {
        Section {
            number("Stitches now", text: $now, hint: "80", whole: true)
            number("Stitches after", text: $after, hint: "90", whole: true)
            Toggle("Knitting in the round", isOn: $round)
            if let start = Int(now), let finish = Int(after), start > 0, finish > 0 {
                if let plan = EvenShaping(from: start, to: finish, inTheRound: round) {
                    answer(plan.text, "\(plan.increasing ? "Increase" : "Decrease") \(abs(finish - start)) stitches, ending with \(finish).")
                        .textSelection(.enabled)
                } else if start == finish {
                    note("Both numbers are the same, so there’s nothing to change.")
                } else {
                    note("That’s too many for one row. Spread it over two or more rows.")
                }
            }
        } header: {
            Text("Increase or decrease across one row")
        } footer: {
            Text("M1 makes one stitch and K2tog knits two together. Use the increase or decrease your pattern names.")
                .font(.faun(16, relativeTo: .footnote))
        }
    }

    private func number(_ label: String, text: Binding<String>, hint: String, whole: Bool = false) -> some View {
        HStack {
            Text(label).accessibilityHidden(true)
            TextField(hint, text: text).keyboardType(whole ? .numberPad : .decimalPad).multilineTextAlignment(.trailing)
                .focused($typing).accessibilityLabel(label).frame(minWidth: 60)
        }
    }
    private func answer(_ result: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(result).font(.faunBold(25, relativeTo: .title3)).foregroundStyle(PurlTheme.ink)
            Text(detail).font(.faun(17, relativeTo: .subheadline)).foregroundStyle(.secondary)
        }.fixedSize(horizontal: false, vertical: true).padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading).listRowBackground(PurlTheme.blush)
            .accessibilityElement(children: .combine)
    }
    private func note(_ text: String) -> some View {
        Text(text).font(.faun(17, relativeTo: .subheadline)).foregroundStyle(.secondary)
    }
}
