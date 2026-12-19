import SwiftUI

@MainActor
struct ChartScanView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let projectID: UUID
    @State private var draft: KnittingChart
    @State private var image: UIImage?
    @State private var mode = ChartScanMode.symbols
    @State private var tolerance = 0.08
    @State private var result: ChartScanResult?
    @State private var editing: ChartSymbol?
    @State private var busy = false
    @State private var status = ""
    @State private var reviewed = false
    @State private var scanTask: Task<ChartScanResult, Error>?
    init(projectID: UUID, chart: KnittingChart) {
        self.projectID = projectID
        _draft = State(initialValue: chart)
        _mode = State(initialValue: chart.colourwork == true ? .colours : .symbols)
    }
    var body: some View {
        NavigationStack {
            Form {
                if let image {
                    Section("1 · Crop & grid") {
                        InteractiveChartCrop(image: image, crop: $draft.crop, rows: draft.rows, columns: draft.columns)
                            .frame(height: 260)
                        Button("Detect grid lines", systemImage: "viewfinder") { detectGrid() }.disabled(busy)
                        Stepper("Rows: \(draft.rows)", value: $draft.rows, in: 1...100)
                        Stepper("Columns: \(draft.columns)", value: $draft.columns, in: 1...100)
                        Text(
                            "Align to a single rectangular repeat with equally sized cells. Confirm every drawn row is included. Charts omitting wrong-side rows or using merged cable cells need manual adaptation."
                        ).font(.custom("Gaegu-Regular", size: 15, relativeTo: .caption)).foregroundStyle(.secondary)
                    }.disabled(busy || result != nil)
                    Section("2 · Group matching cells") {
                        Picker("Chart type", selection: $mode) {
                            ForEach(ChartScanMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                        VStack(alignment: .leading) {
                            Text("Matching tolerance: \(tolerance,specifier:"%.2f")")
                            Slider(value: $tolerance, in: 0.02...0.22)
                        }
                        Text(
                            "Lower tolerance separates similar symbols more strictly. Higher tolerance can merge different symbols. Always compare the draft with the source."
                        ).font(.custom("Gaegu-Regular", size: 15, relativeTo: .caption)).foregroundStyle(.secondary)
                        Button(
                            result == nil ? "Scan cells" : "Discard result & scan again",
                            systemImage: "sparkle.magnifyingglass"
                        ) { scan() }.disabled(busy)
                        if busy { ProgressView("Reading the chart on this iPhone…") }
                        if !status.isEmpty { Text(status).font(.custom("Gaegu-Regular", size: 16, relativeTo: .footnote)).foregroundStyle(.secondary) }
                    }.disabled(busy)
                    if let result {
                        Section("3 · Label each group once") {
                            Text(
                                "These are visual matches, not verified stitch meanings. Tap each group, compare the sample with your pattern's legend, then enter its right-side and wrong-side instructions. A blank cell may mean knit, purl or no stitch depending on the pattern."
                            ).font(.custom("Gaegu-Regular", size: 16, relativeTo: .footnote))
                            ForEach(result.groups) { group in
                                Button {
                                    editing = draft.legend.first { $0.id == group.id }
                                } label: {
                                    HStack(spacing: 12) {
                                        if let sample = sample(group, image: image) {
                                            Image(uiImage: sample).resizable().interpolation(.none).scaledToFit().frame(
                                                width: 48, height: 48
                                            ).background(.white).border(.gray.opacity(0.3))
                                        }
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text("Group \(group.symbol.mark) · \(group.count) cells").font(.custom("Gaegu-Bold", size: 21, relativeTo: .headline))
                                            let symbol = draft.legend.first { $0.id == group.id }
                                            Text(
                                                symbol?.instruction.isEmpty == false
                                                    ? symbol!.instruction : "Tap to label this symbol / colour"
                                            ).font(.custom("Gaegu-Regular", size: 15, relativeTo: .caption)).foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Image(systemName: "pencil")
                                    }
                                }.buttonStyle(.plain)
                            }
                            Text(
                                "\(result.unknownCells) cells need manual mapping. Unlabelled cells will not produce stitch instructions."
                            ).font(.custom("Gaegu-Regular", size: 15, relativeTo: .caption)).foregroundStyle(.secondary)
                        }
                        Section("4 · Review the draft") {
                            ScrollView([.horizontal, .vertical]) {
                                ChartCanvas(chart: draft, cellSize: 26, showImage: true, editing: true) { _, _ in }
                            }.frame(height: 240)
                            Toggle("I checked the groups and grid against my pattern", isOn: $reviewed)
                            Text(
                                "Saving replaces this chart's existing grid and legend and resets its position to row 1. Cancel keeps the previous version."
                            ).font(.custom("Gaegu-Regular", size: 15, relativeTo: .caption)).foregroundStyle(.secondary)
                            Button("Adjust crop or dimensions") {
                                self.result = nil
                                reviewed = false
                            }
                        }
                    }
                } else {
                    Text("Add a chart image before scanning.")
                }
            }.navigationTitle("Scan chart").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") {
                            scanTask?.cancel()
                            dismiss()
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save draft") {
                            store.report {
                                draft.detectionReviewed = reviewed
                                draft.currentRow = 1
                                draft.repeatNumber = 1
                                draft.currentStitch = 0
                                draft.finished = false
                                try store.changeChart(projectID: projectID, chartID: draft.id) { $0 = draft }
                                dismiss()
                            }
                        }.disabled(busy || result == nil || !reviewed)
                    }
                }
                .task { image = draft.imageFilename.flatMap { MediaFiles.preview($0, maxSize: 3000) } }
                .sheet(item: $editing) { symbol in
                    ChartSymbolEditor(original: symbol) { updated in
                        if let i = draft.legend.firstIndex(where: { $0.id == updated.id }) { draft.legend[i] = updated }
                        reviewed = false
                    }
                }
                .onDisappear { scanTask?.cancel() }
        }
    }
    private func detectGrid() {
        guard let image else { return }
        busy = true
        Task { @MainActor in
            defer { busy = false }
            do {
                let raster = try MediaFiles.raster(image).cropped(draft.crop)
                let old = draft.crop
                let detected = await Task.detached(priority: .userInitiated) { ChartRecognition.grid(in: raster) }.value
                if let detected {
                    draft.rows = detected.rows
                    draft.columns = detected.columns
                    draft.crop = ChartCrop(
                        left: old.left + detected.crop.left * old.width, top: old.top + detected.crop.top * old.height,
                        width: detected.crop.width * old.width, height: detected.crop.height * old.height)
                    status =
                        "Found \(detected.rows) rows × \(detected.columns) columns. Check these against the chart before scanning."
                } else {
                    status =
                        "No regular grid was found. Crop more closely, use a clearer image, or enter its row and column counts yourself."
                }
            } catch { status = error.localizedDescription }
        }
    }
    private func scan() {
        guard let image else { return }
        busy = true
        reviewed = false
        Task { @MainActor in
            defer {
                busy = false
                scanTask = nil
            }
            do {
                let raster = try MediaFiles.raster(image).cropped(draft.crop)
                let rows = draft.rows
                let columns = draft.columns
                let mode = mode
                let tolerance = tolerance
                let task = Task.detached(priority: .userInitiated) {
                    try ChartRecognition.scan(raster, rows: rows, columns: columns, mode: mode, tolerance: tolerance)
                }
                scanTask = task
                let detected = try await task.value
                guard !task.isCancelled else { return }
                result = detected
                draft.cells = detected.cells
                draft.legend = detected.groups.map(\.symbol)
                draft.currentRow = 1
                draft.currentStitch = 0
                draft.finished = false
                status = "Found \(detected.groups.count) visual groups. Label each group below."
            } catch is CancellationError { status = "Scan cancelled." } catch { status = error.localizedDescription }
        }
    }
    private func sample(_ group: DetectedSymbolGroup, image: UIImage) -> UIImage? {
        guard let cg = image.cgImage else { return nil }
        let w = Double(cg.width) * draft.crop.width / Double(draft.columns)
        let h = Double(cg.height) * draft.crop.height / Double(draft.rows)
        let rect = CGRect(
            x: Double(cg.width) * draft.crop.left + Double(group.sampleColumn) * w + w * 0.12,
            y: Double(cg.height) * draft.crop.top + Double(draft.rows - group.sampleRow) * h + h * 0.12,
            width: w * 0.76, height: h * 0.76)
        return cg.cropping(to: rect).map { UIImage(cgImage: $0) }
    }
}
