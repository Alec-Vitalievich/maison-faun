import PDFKit
import SwiftUI

@MainActor
struct ChartListView: View {
    @EnvironmentObject private var store: AppStore
    let projectID: UUID
    @State private var adding = false
    @State private var deleting: KnittingChart?
    var body: some View {
        List {
            Section {
                Text(
                    "For linked sections, use Knit from guide. Chart studio tracks practice separately. Keep your place in a lace or colourwork repeat. Add a chart image for row highlighting, or map its symbols for a stitch-by-stitch guide."
                ).font(.faun(18, relativeTo: .subheadline))
            }
            Section("Your charts") {
                ForEach(store.project(projectID)?.charts ?? []) { chart in
                    NavigationLink {
                        ChartReader(projectID: projectID, chartID: chart.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(chart.name).font(.faunBold(21, relativeTo: .headline))
                            Text(
                                "\(chart.columns) columns × \(chart.rows) rows · row \(chart.currentRow) · repeat \(chart.repeatNumber)"
                            ).font(.faun(15, relativeTo: .caption)).foregroundStyle(.secondary)
                        }
                    }.swipeActions {
                        Button("Delete") { deleting = chart }.tint(.red)
                    }
                }
                Button("Add chart", systemImage: "plus") { adding = true }
            }
        }.scrollContentBackground(.hidden).background(PurlTheme.background)
            .navigationTitle("Chart studio").navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $adding) { NewChartView(projectID: projectID) }
            .alert(
                "Delete \(deleting?.name ?? "chart")?",
                isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })
            ) {
                Button("Delete chart", role: .destructive) {
                    if let chart = deleting { delete(chart) }
                    deleting = nil
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Your place in it is deleted too.")
            }
    }
    private func delete(_ chart: KnittingChart) {
        store.report {
            try store.changeProject(projectID) { project in
                project.charts?.removeAll { $0.id == chart.id }
                if var guide = project.pattern {
                    for i in guide.steps.indices where guide.steps[i].chartID == chart.id {
                        guide.steps[i].chartID = nil
                    }
                    project.pattern = guide
                }
            }
        }
        if let name = chart.imageFilename { store.removeUnusedMedia([name]) }
    }
}

@MainActor
private struct NewChartView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let projectID: UUID
    @State private var name = "My chart"
    @State private var rows = 20
    @State private var columns = 20
    @State private var direction = ChartDirection.flatRight
    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $name)
                Stepper("Rows in repeat: \(rows)", value: $rows, in: 1...100)
                Stepper("Columns: \(columns)", value: $columns, in: 1...100)
                DirectionMenu(title: "Reading direction", showsTitle: true, direction: $direction)
                Text(
                    "Row 1 is at the bottom. After creating the chart, add a photo or a PDF page and align the grid to the chart cells. Blank cells are unknown until you map them."
                ).font(.faun(16, relativeTo: .footnote)).foregroundStyle(.secondary)
            }.scrollContentBackground(.hidden).background(PurlTheme.background)
                .navigationTitle("New chart").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Create") {
                            store.report {
                                var chart = KnittingChart(name: name, rows: rows, columns: columns)
                                chart.direction = direction
                                try store.changeProject(projectID) { $0.charts = ($0.charts ?? []) + [chart] }
                                dismiss()
                            }
                        }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
        }
    }
}

@MainActor
struct ChartReader: View {
    @EnvironmentObject private var store: AppStore
    let projectID: UUID
    let chartID: UUID
    @State private var editing = false
    @State private var pdfPicking = false
    @State private var importingChart = false
    @State private var scanningChart = false
    @State private var showImage = true
    @State private var zoom = 28.0
    @State private var settingRepeats = false
    @State private var repeats = ""
    private var chart: KnittingChart? { store.project(projectID)?.charts?.first { $0.id == chartID } }
    private var planned: Int? { chart.flatMap { store.project(projectID)?.plannedRepeats(for: $0) } }
    private func repeatText(_ chart: KnittingChart) -> String {
        guard let planned, chart.repeats, chart.repeatNumber <= planned else { return "Repeat \(chart.repeatNumber)" }
        return "Repeat \(chart.repeatNumber) of \(planned)"
    }
    var body: some View {
        Group {
            if let chart {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack {
                            Text("Row \(chart.currentRow) of \(chart.rows)").font(.faunBold(27, relativeTo: .title2))
                            Spacer()
                            Button {
                                self.repeats = planned.map(String.init) ?? ""
                                settingRepeats = true
                            } label: {
                                Label(repeatText(chart), systemImage: "pencil").font(.faunBold(21, relativeTo: .headline))
                            }
                        }
                        Text(
                            "\(chart.rightSide ? "Right side" : "Wrong side") · \(chart.rightToLeft ? "read right to left ←" : "read left to right →")"
                        ).font(.faun(15, relativeTo: .caption)).foregroundStyle(.secondary)
                        if chart.imageFilename != nil { Toggle("Show chart image", isOn: $showImage) }
                        if chart.imageFilename != nil && showImage && chart.detectionReviewed == false {
                            ChartWindow(chart: chart, height: 380).id(chart.id)
                        } else {
                            ScrollView([.horizontal, .vertical]) {
                                ChartCanvas(chart: chart, cellSize: zoom, showImage: showImage, editing: false) {
                                    row, column in
                                    mutate { value in
                                        value.currentRow = row
                                        value.finished = false
                                        value.currentStitch = value.activeColumns.firstIndex(of: column) ?? 0
                                    }
                                }
                            }.frame(height: 380).background(.white, in: RoundedRectangle(cornerRadius: 12))
                                .pinchToZoom($zoom, in: 16...80)
                            HStack {
                                Image(systemName: "minus.magnifyingglass")
                                Slider(value: $zoom, in: 16...80)
                                Image(systemName: "plus.magnifyingglass")
                            }
                        }
                        PurlCard {
                            VStack(alignment: .leading, spacing: 10) {
                                if chart.finished {
                                    Label(
                                        chart.repeatNumber > 1 ? "Stop here: all \(chart.repeatNumber) repeats done" : "Stop here: chart complete",
                                        systemImage: "checkmark.seal.fill"
                                    ).font(.faunBold(21, relativeTo: .headline))
                                    Button("Work one more repeat", systemImage: "repeat") {
                                        mutate {
                                            $0.finished = false
                                            $0.repeats = true
                                            $0.repeatGoal = min(999, $0.repeatNumber + 1)
                                            $0.advanceRow(repeatGoal: $0.repeatGoal)
                                        }
                                    }
                                } else {
                                    Text(
                                        "Symbol \(chart.activeColumns.isEmpty ? 0 : chart.currentStitch+1) of \(chart.activeColumns.count)"
                                    ).font(.faun(15, relativeTo: .caption)).foregroundStyle(.secondary)
                                    Text(
                                        chart.activeColumns.isEmpty
                                            ? "This row contains only no-stitch cells. Use Next row."
                                            : (chart.currentInstruction
                                                ?? "Map this cell and its side-specific instruction in Edit grid & legend.")
                                    ).font(.faunBold(21, relativeTo: .headline))
                                }
                                Button("Next symbol", systemImage: "arrow.right") {
                                    mutate(knitting: true) { [planned] in _ = $0.advanceStitch(repeatGoal: planned) }
                                }.buttonStyle(PurlPrimaryButtonStyle()).disabled(
                                    chart.currentInstruction == nil || chart.finished)
                                Text(
                                    "A chart symbol may use more than one stitch. The guide follows your legend; no-stitch cells are skipped."
                                ).font(.faun(15, relativeTo: .caption)).foregroundStyle(.secondary)
                            }
                        }
                        HStack {
                            Button("Previous row") {
                                store.report {
                                    try store.changeChart(projectID: projectID, chartID: chartID, undoRow: true) {
                                        $0.previousRow()
                                    }
                                }
                            }.buttonStyle(.bordered)
                            Spacer()
                            Button("Next row", systemImage: "arrow.up") { mutate(knitting: true) { [planned] in $0.advanceRow(repeatGoal: planned) } }
                                .buttonStyle(PurlPrimaryButtonStyle()).disabled(chart.finished)
                        }
                        Text(
                            "Next row works without a transcribed grid. The chart starts again after its last row until the repeats are done. Tap the repeat number to change how many."
                        ).font(.faun(15, relativeTo: .caption)).foregroundStyle(.secondary)
                        Button("Edit grid & legend", systemImage: "square.grid.3x3") { editing = true }
                        Button("Import & crop chart", systemImage: "crop") { importingChart = true }.buttonStyle(
                            PurlPrimaryButtonStyle())
                        if chart.imageFilename != nil {
                            Button("Scan chart symbols / colours", systemImage: "viewfinder") { scanningChart = true }
                            if chart.detectionReviewed == false {
                                Text("Review the scanned grid and legend before following stitch instructions.").font(
                                    .caption)
                            }
                        }
                        DisclosureGroup("Chart image") {
                            VStack(alignment: .leading, spacing: 12) {
                                Button("Choose image or PDF, then crop") { importingChart = true }
                                if store.project(projectID)?.pattern != nil {
                                    Button("Use a page from my pattern PDF", systemImage: "doc") { pdfPicking = true }
                                }
                                Text(
                                    "Use Scan chart to detect grid lines and group matching symbols or colours. Label each group against your pattern’s legend, then review the draft."
                                ).font(.faun(15, relativeTo: .caption)).foregroundStyle(.secondary)
                                Text(
                                    "Replacing an image keeps your existing grid. Check it matches, or erase the grid in the editor before mapping a different chart."
                                ).font(.faun(15, relativeTo: .caption)).foregroundStyle(.secondary)
                            }.padding(.vertical, 8)
                        }
                    }.padding(18)
                }.background(PurlTheme.background)
            } else {
                ContentUnavailableView("Chart not found", systemImage: "square.grid.3x3")
            }
        }.navigationTitle(Look.title(chart?.name ?? "Chart")).navigationBarTitleDisplayMode(.inline)
            .alert("How many repeats?", isPresented: $settingRepeats) {
                TextField("Repeats", text: $repeats).keyboardType(.numberPad)
                Button("Save") { setRepeats(Int(repeats) ?? 1) }.disabled(!(1...999).contains(Int(repeats) ?? 0))
                Button("Keep repeating") { setRepeats(0) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Enter how many times your pattern works this chart. Choose Keep repeating for no limit.")
            }
            .sheet(isPresented: $editing) { if let chart { ChartEditor(projectID: projectID, chart: chart) } }
            .sheet(isPresented: $pdfPicking) {
                if let guide = store.project(projectID)?.pattern {
                    ChartImportView(initialPDF: AppStore.patternsDirectory.appendingPathComponent(guide.filename)) {
                        bytes in
                        try replaceImage(bytes)
                        pdfPicking = false
                    }
                }
            }
            .sheet(isPresented: $importingChart) {
                ChartImportView { bytes in
                    try replaceImage(bytes)
                    importingChart = false
                }
            }
            .sheet(isPresented: $scanningChart) { if let chart { ChartScanView(projectID: projectID, chart: chart) } }
    }
    private func mutate(knitting: Bool = false, _ change: (inout KnittingChart) -> Void) {
        store.report { try store.changeChart(projectID: projectID, chartID: chartID, knitting: knitting, change) }
    }
    private func setRepeats(_ count: Int) {
        mutate {
            $0.repeats = true
            $0.repeatGoal = count
            if count == 0 || count > $0.repeatNumber { $0.finished = false }
        }
    }
    private func replaceImage(_ bytes: Data) throws {
        let old = chart?.imageFilename
        let name = try store.saveImage(bytes)
        do {
            try store.changeChart(projectID: projectID, chartID: chartID) {
                $0.imageFilename = name
                $0.crop = ChartCrop()
                $0.detectionReviewed = false
            }
        } catch {
            store.removeUnusedMedia([name])
            throw error
        }
        if let old { store.removeUnusedMedia([old]) }
    }
}

@MainActor
struct ChartCanvas: View {
    let chart: KnittingChart
    let cellSize: Double
    let showImage: Bool
    let editing: Bool
    var onCell: (Int, Int) -> Void
    @State private var image: UIImage?
    private var cropped: UIImage? {
        guard let cg = image?.cgImage else { return nil }
        let crop = chart.crop
        let rect = CGRect(
            x: Double(cg.width) * crop.left, y: Double(cg.height) * crop.top, width: Double(cg.width) * crop.width,
            height: Double(cg.height) * crop.height)
        guard let result = cg.cropping(to: rect) else { return nil }
        return UIImage(cgImage: result)
    }
    var body: some View {
        let photo = cropped
        let width = CGFloat(chart.columns) * cellSize
        let height =
            (showImage && photo != nil)
            ? width * (photo!.size.height / photo!.size.width) : CGFloat(chart.rows) * cellSize
        let rowHeight = height / CGFloat(chart.rows)
        ZStack(alignment: .topLeading) {
            Color.white.frame(width: width, height: height)
            if showImage, let photo { Image(uiImage: photo).resizable().frame(width: width, height: height) }
            Canvas { context, size in
                for row in 1...chart.rows {
                    let y = height - CGFloat(row) * rowHeight
                    for column in 0..<chart.columns {
                        let rect = CGRect(x: CGFloat(column) * cellSize, y: y, width: cellSize, height: rowHeight)
                        let symbol = chart.symbol(row: row, column: column)
                        if !showImage || photo == nil || (editing && symbol != nil) {
                            context.fill(
                                Path(rect),
                                with: .color(
                                    Color(chartHex: symbol?.colour ?? "FFFFFF").opacity(
                                        showImage && photo != nil ? 0.8 : 1)))
                            context.draw(
                                Text(symbol?.mark ?? "?").font(.system(size: min(cellSize, rowHeight) * 0.43))
                                    .foregroundColor(symbol?.lightMark == true ? .white : .black),
                                at: CGPoint(x: rect.midX, y: rect.midY))
                        }
                        context.stroke(Path(rect), with: .color(.black.opacity(0.2)), lineWidth: 0.6)
                    }
                    context.draw(
                        Text("\(row)").font(.system(size: 11)).foregroundColor(.black),
                        at: CGPoint(x: width + 15, y: y + rowHeight / 2))
                }
                if !editing {
                    let top = chart.finished ? 0 : height - CGFloat(chart.currentRow - 1) * rowHeight
                    context.fill(
                        Path(CGRect(x: 0, y: top, width: width, height: height - top)),
                        with: .color(Color(chartHex: "98C8AB").opacity(0.46)))
                }
                if !chart.finished {
                    let band = CGRect(
                        x: 0, y: height - CGFloat(chart.currentRow) * rowHeight, width: width, height: rowHeight)
                    context.fill(Path(band), with: .color(Color(chartHex: "FFCDDC").opacity(0.2)))
                    context.stroke(
                        Path(band.insetBy(dx: 1.8, dy: 1.8)), with: .color(Color(chartHex: "BF3864")), lineWidth: 3.6)
                    if chart.detectionReviewed != false, let column = chart.currentColumn {
                        let rect = CGRect(
                            x: CGFloat(column) * cellSize, y: band.minY, width: cellSize, height: rowHeight)
                        context.stroke(
                            Path(rect.insetBy(dx: 2, dy: 2)), with: .color(Color(red: 0.05, green: 0.4, blue: 0.36)),
                            lineWidth: 3)
                    }
                }
            }.frame(width: width + 30, height: height)
        }.frame(width: width + 30, height: height).contentShape(Rectangle())
            .gesture(
                SpatialTapGesture().onEnded { value in
                    guard value.location.x >= 0, value.location.x < width, value.location.y >= 0,
                        value.location.y < height
                    else { return }
                    let column = Int(value.location.x / cellSize)
                    let row = chart.rows - Int(value.location.y / rowHeight)
                    onCell(row, column)
                }
            )
            .accessibilityLabel(
                "Chart. Highlighted row \(chart.currentRow), repeat \(chart.repeatNumber). Use the row and symbol buttons below to advance."
            )
            .task(id: chart.imageFilename) {
                image = chart.imageFilename.flatMap { MediaFiles.preview($0, maxSize: 3000) }
            }
    }
}

extension Color {
    init(chartHex: String) {
        let value = UInt64(chartHex.replacingOccurrences(of: "#", with: ""), radix: 16) ?? 0xFFFFFF
        self.init(
            red: Double((value >> 16) & 255) / 255, green: Double((value >> 8) & 255) / 255,
            blue: Double(value & 255) / 255)
    }
}

@MainActor
private struct ChartEditor: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let projectID: UUID
    private let original: KnittingChart
    @State private var draft: KnittingChart
    @State private var selected = "knit"
    @State private var editingSymbol: ChartSymbol?
    @State private var fillAll = false
    @State private var cell = 30.0
    init(projectID: UUID, chart: KnittingChart) {
        self.projectID = projectID
        original = chart
        _draft = State(initialValue: chart)
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("Map the chart") {
                    Text(
                        "Choose a symbol, then tap its cells. Presets are examples: edit their instructions to match your pattern's own legend, including wrong-side instructions."
                    ).font(.faun(15, relativeTo: .caption)).foregroundStyle(.secondary)
                    ScrollView(.horizontal) {
                        HStack {
                            ForEach(draft.legend) { symbol in
                                Button {
                                    selected = symbol.id
                                } label: {
                                    Text(symbol.mark).frame(width: 44, height: 44).foregroundStyle(symbol.lightMark ? .white : .black).background(
                                        Color(chartHex: symbol.colour), in: RoundedRectangle(cornerRadius: 8)
                                    ).overlay(
                                        RoundedRectangle(cornerRadius: 8).stroke(
                                            selected == symbol.id ? Color.pink : .clear, lineWidth: 3))
                                }.buttonStyle(.plain).accessibilityLabel(symbol.instruction)
                            }
                            Button("Erase") { selected = "" }.buttonStyle(.bordered)
                        }.padding(4)
                    }
                    ScrollView([.horizontal, .vertical]) {
                        ChartCanvas(chart: draft, cellSize: cell, showImage: true, editing: true) { row, column in
                            draft.cells[(row - 1) * draft.columns + column] = selected
                        }
                    }.frame(height: 300).pinchToZoom($cell, in: 16...80)
                    Stepper("Editing row: \(draft.currentRow)", value: $draft.currentRow, in: 1...draft.rows)
                    Button("Fill this row with selected symbol") {
                        for c in 0..<draft.columns {
                            draft.cells[(draft.currentRow - 1) * draft.columns + c] = selected
                        }
                    }
                    Button("Fill all cells…") { fillAll = true }
                }
                Section("Stitch & colour legend") {
                    ForEach(draft.legend) { symbol in
                        Button {
                            editingSymbol = symbol
                        } label: {
                            HStack {
                                Text(symbol.mark).frame(width: 32, height: 32).foregroundStyle(symbol.lightMark ? .white : .black).background(
                                    Color(chartHex: symbol.colour), in: RoundedRectangle(cornerRadius: 6))
                                VStack(alignment: .leading) {
                                    Text(symbol.instruction)
                                    Text(
                                        symbol.wrongSideInstruction.isEmpty
                                            ? "Set a wrong-side instruction if needed"
                                            : "WS: \(symbol.wrongSideInstruction)"
                                    ).font(.faun(15, relativeTo: .caption)).foregroundStyle(.secondary)
                                }
                            }
                        }.buttonStyle(.plain)
                    }
                    Button("Add custom stitch / colour", systemImage: "plus") {
                        editingSymbol = ChartSymbol(mark: "", instruction: "", colour: "FFBDD6")
                    }
                }
                Section("Reading & repeats") {
                    TextField("Chart name", text: $draft.name)
                    DirectionMenu(title: "Direction", showsTitle: true, direction: $draft.direction)
                    Toggle("First row is a right-side row", isOn: $draft.rowOneIsRightSide).disabled(
                        draft.direction == .round)
                    Toggle("Repeat after the last row", isOn: $draft.repeats)
                    if draft.repeats {
                        Toggle(
                            "Stop after a number of repeats",
                            isOn: Binding(
                                get: { (draft.repeatGoal ?? store.project(projectID)?.plannedRepeats(for: draft) ?? 0) > 0 },
                                set: { draft.repeatGoal = $0 ? max(1, draft.repeatNumber) : 0 }))
                        if let goal = draft.repeatGoal ?? store.project(projectID)?.plannedRepeats(for: draft), goal > 0 {
                            Stepper("Repeats: \(goal)", value: Binding(get: { goal }, set: { draft.repeatGoal = $0 }), in: 1...999)
                        }
                    }
                    Toggle(
                        "Include chart rows in weekly totals",
                        isOn: Binding(
                            get: { draft.countsTowardStatistics ?? false }, set: { draft.countsTowardStatistics = $0 }))
                    Text("Keep this off if you also count these rows with a project counter.").font(.faun(15, relativeTo: .caption))
                        .foregroundStyle(.secondary)
                    Stepper("Repeat number: \(draft.repeatNumber)", value: $draft.repeatNumber, in: 1...9999)
                    Text(
                        "Saving grid changes starts at the first symbol of the chosen row. No-stitch cells are skipped. An unmapped cell or missing side-specific instruction stops symbol-by-symbol advancement."
                    ).font(.faun(15, relativeTo: .caption)).foregroundStyle(.secondary)
                }
                if let file = draft.imageFilename {
                    Section("Align the grid to your photo") {
                        CropPreview(filename: file, crop: draft.crop).frame(height: 240)
                        cropSlider("Left", value: $draft.crop.left, range: 0...max(0, 1 - draft.crop.width))
                        cropSlider("Top", value: $draft.crop.top, range: 0...max(0, 1 - draft.crop.height))
                        cropSlider("Width", value: $draft.crop.width, range: 0.05...max(0.05, 1 - draft.crop.left))
                        cropSlider("Height", value: $draft.crop.height, range: 0.05...max(0.05, 1 - draft.crop.top))
                        Text(
                            "Shrink Width and Height first, then move Left and Top. Align the pink border with the outer edges of the stitch cells, excluding row numbers and the legend. Use a straight, undistorted image."
                        ).font(.faun(15, relativeTo: .caption)).foregroundStyle(.secondary)
                    }
                }
            }.scrollContentBackground(.hidden).background(PurlTheme.background)
                .navigationTitle("Edit chart").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            store.report {
                                draft.currentStitch = 0
                                // A new name or colour doesn’t undo a chart you’ve finished.
                                if draft.cells != original.cells || draft.rows != original.rows
                                    || draft.columns != original.columns
                                {
                                    draft.finished = false
                                }
                                draft.detectionReviewed = true
                                try store.changeChart(projectID: projectID, chartID: draft.id) { $0 = draft }
                                dismiss()
                            }
                        }.disabled(draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .confirmationDialog(
                    "Replace every cell with the selected symbol? You can cancel the editor to discard changes.",
                    isPresented: $fillAll, titleVisibility: .visible
                ) {
                    Button("Fill all cells", role: .destructive) {
                        draft.cells = Array(repeating: selected, count: draft.rows * draft.columns)
                    }
                }
                .sheet(item: $editingSymbol) { symbol in
                    ChartSymbolEditor(original: symbol) { updated in
                        if let index = draft.legend.firstIndex(where: { $0.id == updated.id }) {
                            draft.legend[index] = updated
                        } else {
                            draft.legend.append(updated)
                        }
                        selected = updated.id
                    }
                }
        }
    }
    private func cropSlider(_ label: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading) {
            Text("\(label): \(Int(value.wrappedValue*100))%").font(.faun(15, relativeTo: .caption))
            Slider(value: value, in: range.lowerBound == range.upperBound ? 0...0.0001 : range).disabled(
                range.lowerBound == range.upperBound)
        }
    }
}

@MainActor
private struct CropPreview: View {
    let filename: String
    let crop: ChartCrop
    @State private var photo: UIImage?
    var body: some View {
        GeometryReader { geometry in
            if let photo {
                let ratio = min(geometry.size.width / photo.size.width, geometry.size.height / photo.size.height)
                let width = photo.size.width * ratio
                let height = photo.size.height * ratio
                ZStack(alignment: .topLeading) {
                    Image(uiImage: photo).resizable().frame(width: width, height: height)
                    Rectangle().stroke(.pink, lineWidth: 3).frame(
                        width: width * crop.width, height: height * crop.height
                    ).offset(x: width * crop.left, y: height * crop.top)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }.task(id: filename) { photo = MediaFiles.preview(filename) }
    }
}

@MainActor
struct ChartSymbolEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var symbol: ChartSymbol
    @State private var colour: Color
    let save: (ChartSymbol) -> Void
    init(original: ChartSymbol, save: @escaping (ChartSymbol) -> Void) {
        _symbol = State(initialValue: original)
        _colour = State(initialValue: Color(chartHex: original.colour))
        self.save = save
    }
    var body: some View {
        NavigationStack {
            Form {
                TextField("Short symbol, e.g. K or A", text: $symbol.mark)
                TextField("Right-side instruction", text: $symbol.instruction, axis: .vertical)
                TextField("Wrong-side instruction", text: $symbol.wrongSideInstruction, axis: .vertical)
                ColorPicker("Cell colour", selection: $colour, supportsOpacity: false)
                Toggle("No stitch: skip this cell", isOn: $symbol.noStitch)
                Text(
                    "Enter exactly what this symbol means in your pattern. Cable symbols and decreases can involve several stitches."
                ).font(.faun(16, relativeTo: .footnote)).foregroundStyle(.secondary)
            }.scrollContentBackground(.hidden).background(PurlTheme.background)
                .navigationTitle(Look.title("Chart legend")).navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            var r: CGFloat = 0
                            var g: CGFloat = 0
                            var b: CGFloat = 0
                            var a: CGFloat = 0
                            UIColor(colour).getRed(&r, green: &g, blue: &b, alpha: &a)
                            symbol.colour = String(format: "%02X%02X%02X", Int(r * 255), Int(g * 255), Int(b * 255))
                            save(symbol)
                            dismiss()
                        }.disabled(
                            symbol.mark.isEmpty || symbol.mark.count > 5
                                || (!symbol.noStitch
                                    && symbol.instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        )
                    }
                }
        }
    }
}

@MainActor
private struct ChartPDFPicker: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let guide: PatternGuide
    var use: (Data) throws -> Void
    @State private var page = 1
    @State private var preview: UIImage?
    var body: some View {
        NavigationStack {
            Form {
                Stepper("PDF page \(page)", value: $page, in: 1...max(1, guide.pages.count))
                if let preview { Image(uiImage: preview).resizable().scaledToFit() }
                Button("Use this page") {
                    store.report {
                        guard let bytes = preview?.jpegData(compressionQuality: 0.95) else {
                            throw PurlError.message("This PDF page could not be rendered.")
                        }
                        try use(bytes)
                    }
                }.buttonStyle(PurlPrimaryButtonStyle()).disabled(preview == nil)
                Text("Next, open Edit grid & legend and crop to the chart cells.").font(.faun(15, relativeTo: .caption)).foregroundStyle(
                    .secondary)
            }.scrollContentBackground(.hidden).background(PurlTheme.background)
                .navigationTitle("Chart from PDF").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
                .task(id: page) {
                    if let pdf = PDFDocument(url: AppStore.patternsDirectory.appendingPathComponent(guide.filename)),
                        let source = pdf.page(at: page - 1)
                    {
                        let bounds = source.bounds(for: .mediaBox)
                        let scale = 2600 / max(1, max(bounds.width, bounds.height))
                        preview = source.thumbnail(
                            of: CGSize(width: bounds.width * scale, height: bounds.height * scale), for: .mediaBox)
                    } else {
                        preview = nil
                    }
                }
        }
    }
}
