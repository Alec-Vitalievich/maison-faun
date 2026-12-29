import SwiftUI
import UIKit

@MainActor
struct ChartAlignment: View {
    @Environment(\.dismiss) private var dismiss
    let url: URL
    let pageCount: Int
    @State private var item: ChartProposal
    let save: (ChartProposal) -> Void
    @State private var image: UIImage?
    @State private var fault: String?
    @State private var corner = 0
    @State private var busy = false
    init(url: URL, pageCount: Int, original: ChartProposal, save: @escaping (ChartProposal) -> Void) {
        self.url = url
        self.pageCount = pageCount
        self.save = save
        _item = State(initialValue: original)
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    TextField("Chart name", text: $item.title, axis: .vertical).font(.faunBold(24, relativeTo: .title3)).textFieldStyle(
                        .roundedBorder)
                    Stepper("Page \(item.page) of \(pageCount)", value: $item.page, in: 1...max(1, pageCount))
                        .disabled(busy)
                    if let image {
                        InteractiveChartCrop(
                            image: image, crop: $item.grid.crop, rows: item.grid.rows, columns: item.grid.columns
                        )
                        .frame(height: 400).padding(12).background(.white, in: RoundedRectangle(cornerRadius: 18))
                        Text(
                            "Drag the two rings to the outer grid lines. Pinch to zoom in, or tap a corner to go to it. Leave the numbers and key outside. Check for any cut-off rows."
                        ).font(.faun(16, relativeTo: .footnote))
                        Button("Find grid inside selection", systemImage: "viewfinder") { findGrid(image) }.disabled(
                            busy)
                        if busy { ProgressView() }
                        PurlCard {
                            VStack(spacing: 14) {
                                Stepper("\(item.grid.columns) stitches", value: $item.grid.columns, in: 1...100)
                                Divider()
                                Stepper("\(item.grid.rows) rows", value: $item.grid.rows, in: 1...100)
                            }.font(.faunBold(21, relativeTo: .headline))
                        }
                        HStack(spacing: 14) {
                            closeUp(image, lower: false)
                            closeUp(image, lower: true)
                        }
                        Picker("Corner", selection: $corner) {
                            Text("Top left").tag(0)
                            Text("Bottom right").tag(1)
                        }.pickerStyle(.segmented)
                        HStack {
                            ForEach(["left", "right", "up", "down"], id: \.self) { key in
                                Button {
                                    nudge(key, image)
                                } label: {
                                    Image(systemName: "arrow." + key).frame(maxWidth: .infinity, minHeight: 35)
                                }.buttonStyle(.bordered).accessibilityLabel("Move \(key) one pixel")
                            }
                        }
                        Text(
                            "Move the selected corner one pixel at a time. Check that the rose lines follow the printed cells."
                        ).font(.faun(15, relativeTo: .caption))
                    }
                    if let fault { Text(fault).foregroundStyle(.red).font(.faun(16, relativeTo: .footnote)) }
                    Toggle("Colourwork", isOn: $item.colourwork)
                    DirectionMenu(title: "Direction", direction: $item.direction)
                    Button {
                        item.confirmed = true
                        save(item)
                        dismiss()
                    } label: {
                        Text("Confirm \(item.grid.columns) × \(item.grid.rows) grid").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PurlPrimaryButtonStyle()).disabled(
                        image == nil || busy || item.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }.padding(18)
            }.background(PurlTheme.background)
                .navigationTitle(Look.title("Line up the chart")).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
                .task(id: item.page) {
                    if image != nil { item.grid.crop = ChartCrop(left: 0.05, top: 0.05, width: 0.9, height: 0.9) }
                    image = nil
                    do {
                        image = try PatternSource.page(url, number: item.page)
                        fault = nil
                    } catch { fault = error.localizedDescription }
                }
        }
    }

    private func findGrid(_ image: UIImage) {
        do {
            let old = item.grid.crop
            let raster = try MediaFiles.raster(image).cropped(old)
            busy = true
            fault = nil
            Task { @MainActor in
                defer { busy = false }
                let grid = await Task.detached(priority: .userInitiated) {
                    GridFinder.find(raster).max { $0.rows * $0.columns < $1.rows * $1.columns }
                        ?? ChartRecognition.grid(in: raster)
                }.value
                guard let grid else {
                    fault = "No regular grid found. Include all four edges, or adjust the count by hand."
                    return
                }
                let b = grid.crop
                item.grid = DetectedGrid(
                    rows: grid.rows, columns: grid.columns,
                    crop: ChartCrop(
                        left: old.left + b.left * old.width, top: old.top + b.top * old.height,
                        width: b.width * old.width, height: b.height * old.height))
            }
        } catch { fault = error.localizedDescription }
    }

    private func nudge(_ key: String, _ image: UIImage) {
        let dx: Double = (key == "left" ? -1 : key == "right" ? 1 : 0) / Double(image.size.width)
        let dy: Double = (key == "up" ? -1 : key == "down" ? 1 : 0) / Double(image.size.height)
        var b = item.grid.crop
        if corner == 0 {
            b.left += dx
            b.top += dy
            b.width -= dx
            b.height -= dy
        } else {
            b.width += dx
            b.height += dy
        }
        guard b.left >= 0, b.top >= 0, b.width >= 0.008, b.height >= 0.008,
            b.left + b.width <= 1.000001, b.top + b.height <= 1.000001
        else { return }
        item.grid.crop = b
    }

    private func closeUp(_ image: UIImage, lower: Bool) -> some View {
        let b = item.grid.crop
        let x = CGFloat(b.left + (lower ? b.width : 0))
        let y = CGFloat(b.top + (lower ? b.height : 0))
        return GeometryReader { s in
            let cell = image.size.width * CGFloat(b.width) / CGFloat(item.grid.columns)
            let ratio: CGFloat = min(6, max(0.4, 38 / max(cell, 0.01)))
            let w = image.size.width * ratio
            let h = image.size.height * ratio
            let left = s.size.width * (lower ? 0.82 : 0.18) - x * w
            let top = s.size.height * (lower ? 0.80 : 0.20) - y * h
            ZStack(alignment: .topLeading) {
                Image(uiImage: image).resizable().frame(width: w, height: h).offset(x: left, y: top)
                GridLines(rows: item.grid.rows, columns: item.grid.columns)
                    .frame(width: w * CGFloat(b.width), height: h * CGFloat(b.height))
                    .offset(x: left + w * CGFloat(b.left), y: top + h * CGFloat(b.top))
            }.frame(width: s.size.width, height: s.size.height, alignment: .topLeading)
                .background(.white).clipShape(RoundedRectangle(cornerRadius: 12))
                // The enlarged picture reaches far outside this box, and would take taps meant for the page above.
                .allowsHitTesting(false).contentShape(Rectangle())
                .overlay(
                    RoundedRectangle(cornerRadius: 12).stroke(
                        corner == (lower ? 1 : 0) ? PurlTheme.thread : .clear, lineWidth: 2)
                )
                .onTapGesture { corner = lower ? 1 : 0 }
        }.frame(height: 105)
    }
}

/// A menu picker always shows its choice in the iPhone’s own font, so this one draws its own label.
struct DirectionMenu: View {
    let title: String
    var showsTitle = false
    @Binding var direction: ChartDirection
    var body: some View {
        HStack {
            if showsTitle {
                Text(title).accessibilityHidden(true)
                Spacer()
            }
            Menu {
                Picker(title, selection: $direction) {
                    ForEach(ChartDirection.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.inline)
            } label: {
                HStack(spacing: 6) {
                    Text(direction.rawValue).multilineTextAlignment(showsTitle ? .trailing : .leading)
                    Image(systemName: "chevron.up.chevron.down").imageScale(.small)
                }.font(.faun(18, relativeTo: .body)).frame(minHeight: 44).contentShape(Rectangle())
            }.accessibilityLabel(title).accessibilityValue(direction.rawValue)
        }
    }
}
