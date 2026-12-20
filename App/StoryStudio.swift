import Photos
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

@MainActor
struct StoryStudio: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    var projectID: UUID?
    var report: ActivityReport? = nil
    @State private var custom: UIImage?
    @State private var photo: PhotosPickerItem?
    @State private var transparent = false
    @State private var share: StoryExport?
    @State private var notice = ""
    @State private var standalone = false

    @State private var exporting = false
    @State private var snapshot = Date()

    private var project: KnittingProject? { projectID.flatMap { store.project($0) } }
    private var artwork: StoryArtwork {
        let p = project
        let events = (store.data.rowEvents ?? []).filter { $0.projectID == projectID }
        let allRows = max(0, events.isEmpty ? (p?.rowCounter?.value ?? 0) : events.reduce(0) { $0 + $1.delta })
        let days = projectID.map { store.data.activeDays(projectID: $0, now: snapshot) } ?? 0
        var art = StoryArtwork(
            title: p?.name ?? "My knitting", period: report?.label ?? "Project total",
            duration: report?.duration ?? ActivityReport.duration(p?.clock.elapsed(at: snapshot) ?? 0),
            rows: report?.rows ?? allRows, days: report?.days ?? days,
            background: transparent ? nil : custom, transparent: transparent, fawn: true)
        art.design = design
        return art
    }

    var body: some View {
        NavigationStack {
            editor.background(PurlTheme.background)
                .navigationTitle("My knitting story").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
                .onAppear {
                    if !standalone {
                        standalone = true
                        if let data = UserDefaults.standard.data(forKey: templateKey),
                            let stored = try? JSONDecoder().decode(StoryDesign.self, from: data)
                        {
                            design = stored
                        }
                        if let file = project?.coverFilename { custom = MediaFiles.preview(file, maxSize: 2000) }
                    }
                }
                .onChange(of: photo) { _, choice in
                    guard let choice else { return }
                    Task { @MainActor in
                        defer { photo = nil }
                        do {
                            guard let bytes = try await choice.loadTransferable(type: Data.self) else {
                                throw PurlError.message("Could not read this photo.")
                            }
                            custom = try PatternSource.image(bytes)
                        } catch { notice = error.localizedDescription }
                    }
                }
                .fullScreenCover(isPresented: $expanded) { expandedEditor }
                .sheet(item: $share) { item in StoryShare(url: item.url) }
        }
    }

    @State private var design = StoryDesign()
    @State private var selected = StoryPart.title
    @State private var clean = false
    @State private var reset = false
    @State private var saved = false
    private var templateKey: String { report == nil ? "story.project.style.v1" : "story.progress.style.v1" }
    private var item: Binding<StoryItem> {
        let part = selected
        return Binding(
            get: { design[part] },
            set: {
                design[part] = $0
                saved = false
            })
    }

    private func canvas(_ zoom: CGFloat) -> some View {
        var view = artwork
        if !clean {
            view.selection = selected
            view.choose = {
                selected = $0
                if expanded { tools = true }
            }
            view.move = { part, origin, delta in
                selected = part
                design.move(part, from: origin, by: delta, zoom: zoom)
                saved = false
            }
        }
        return view.scaleEffect(zoom).frame(width: 360 * zoom, height: 640 * zoom)
            .background(transparent ? Color(chartHex: "63505C") : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    @State private var expanded = false
    @State private var tools = false

    private var expandedEditor: some View {
        GeometryReader { geo in
            let zoom = min(geo.size.width / 360, max(1, geo.size.height - 54) / 640)
            VStack(spacing: 0) {
                canvas(zoom).frame(maxWidth: .infinity, maxHeight: .infinity)
                HStack {
                    Button("Back") { expanded = false }
                    Spacer()
                    Menu {
                        ForEach(StoryPart.allCases, id: \.self) { part in
                            Button(part.rawValue + (design[part].visible ? "" : " · hidden")) {
                                selected = part
                                clean = false
                                tools = true
                            }
                        }
                    } label: {
                        Label(selected.rawValue, systemImage: "chevron.down")
                    }
                    Spacer()
                    Button("Style") {
                        clean = false
                        tools = true
                    }
                    Spacer()
                    Button(clean ? "Edit" : "Preview") { clean.toggle() }
                }.font(.subheadline.bold()).padding(.horizontal, 16).frame(height: 52)
            }
        }.background(Color.black.ignoresSafeArea()).tint(.white)
            .sheet(isPresented: $tools) {
                ScrollView {
                    VStack(spacing: 16) {
                        HStack {
                            Text(selected.rawValue).font(.headline)
                            Spacer()
                            Button("Done") { tools = false }
                        }
                        inspector.id(selected)
                        Toggle("Soft shadow", isOn: $design.shadow)
                        if !transparent { Slider(value: $design.shade, in: 0...1) { Text("Darken photo") } }
                    }.padding(20)
                }.presentationDetents([.height(260), .medium, .large])
                    .presentationBackgroundInteraction(.enabled(upThrough: .medium))
                    .presentationDragIndicator(.visible).tint(PurlTheme.thread)
            }
    }

    private var editor: some View {
        GeometryReader { geo in
            let h = min(geo.size.height * 0.55, (geo.size.width - 24) * 640 / 360)
            VStack(spacing: 6) {
                canvas(max(1, h) / 640)
                HStack {
                    Button {
                        clean = false
                        expanded = true
                    } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right").frame(width: 38, height: 44)
                    }.accessibilityLabel("Edit full screen")
                    Picker("Component", selection: $selected) {
                        ForEach(StoryPart.allCases, id: \.self) { part in
                            Text(part.rawValue + (design[part].visible ? "" : " · hidden")).tag(part)
                        }
                    }.pickerStyle(.menu)
                    Spacer()
                    Button(clean ? "Edit" : "Preview") { clean.toggle() }
                    Button {
                        output(.share)
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("Share story").frame(width: 44, height: 44)
                }.padding(.horizontal, 16)
                Divider()
                ScrollView {
                    VStack(spacing: 14) {
                        inspector.id(selected)
                        Divider()
                        extras
                    }.padding(.horizontal, 20).padding(.bottom, 28)
                }.scrollDismissesKeyboard(.interactively)
            }
            .onChange(of: design.shade) { _, _ in saved = false }
            .onChange(of: design.shadow) { _, _ in saved = false }
            .onChange(of: selected) { _, _ in clean = false }
            .disabled(exporting)
        }
    }

    private var inspector: some View {
        VStack(spacing: 12) {
            Toggle("Show " + selected.rawValue.lowercased(), isOn: item.visible)
            if design[selected].visible {
                Text("Drag a component on the story or choose it from the menu.")
                    .font(.footnote).foregroundStyle(.secondary)
                HStack {
                    Text("Size")
                    Slider(value: item.size, in: 8...(selected.text ? 100 : 300), step: 1)
                    Text("\(Int(design[selected].size))").monospacedDigit()
                }
                if selected != .deer {
                    HStack {
                        ForEach(["FFDAE7", "FFFFFF", "FFF1D6", "C68FA2", "752B4C", "35222C"], id: \.self) { hex in
                            Button {
                                item.ink.wrappedValue = hex
                            } label: {
                                Circle().fill(Color(chartHex: hex)).frame(width: 25, height: 25)
                                    .overlay(Circle().stroke(Color.secondary.opacity(0.45)))
                            }.accessibilityLabel("Colour " + hex)
                        }
                        Spacer()
                        ColorPicker("Colour", selection: ink, supportsOpacity: false).labelsHidden()
                    }
                }
                if selected.text {
                    Picker("Font", selection: item.font) {
                        ForEach(["Ballet", "Gaegu", "Rounded", "Serif"], id: \.self) { Text($0).tag($0) }
                    }.pickerStyle(.segmented)
                    TextField(artwork.value(selected), text: item.wording, axis: .vertical)
                        .textFieldStyle(.roundedBorder).lineLimit(1...3)
                    if selected == .rows || selected == .days {
                        TextField(artwork.unit(selected), text: item.subtitle).textFieldStyle(.roundedBorder)
                    }
                    Text("Leave blank for the original wording. Changes only affect this story.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                DisclosureGroup("Fine-tune position") {
                    HStack {
                        Text("Across")
                        Slider(value: item.x, in: 0...360, step: 1)
                    }
                    HStack {
                        Text("Down")
                        Slider(value: item.y, in: 0...640, step: 1)
                    }
                }
                HStack {
                    Text("Opacity")
                    Slider(value: item.opacity, in: 0.1...1)
                }
                HStack {
                    Button("Centre") { item.x.wrappedValue = 180 }
                    Spacer()
                    Button("Bring forward") {
                        design.order.removeAll { $0 == selected }
                        design.order.append(selected)
                        saved = false
                    }
                }
            }
            Button("Reset " + selected.rawValue.lowercased()) { item.wrappedValue = selected.initial }
        }
    }

    private var ink: Binding<Color> {
        let target = item.ink
        return Binding(
            get: { Color(chartHex: target.wrappedValue) },
            set: { colour in
                var r: CGFloat = 0
                var g: CGFloat = 0
                var b: CGFloat = 0
                var a: CGFloat = 0
                if UIColor(colour).getRed(&r, green: &g, blue: &b, alpha: &a) {
                    let bytes = [r, g, b].map { Int((min(1, max(0, $0)) * 255).rounded()) }
                    target.wrappedValue = String(format: "%02X%02X%02X", bytes[0], bytes[1], bytes[2])
                }
            })
    }
    private var extras: some View {
        VStack(spacing: 14) {
            Toggle("Soft shadow", isOn: $design.shadow)
            Toggle("Transparent overlay", isOn: $transparent)
            if !transparent {
                HStack {
                    Text("Darken photo")
                    Slider(value: $design.shade, in: 0...1)
                }
                HStack {
                    PhotosPicker(selection: $photo, matching: .images) { Label("Choose photo", systemImage: "photo") }
                    Spacer()
                    Button("Use garden") { custom = nil }
                }
            } else {
                Text("The grey background is only for preview. Copy the PNG to paste over a photo.").font(.footnote)
            }
            HStack {
                Button(saved ? "Layout saved" : "Save layout") {
                    if let data = try? JSONEncoder().encode(design.template()) {
                        UserDefaults.standard.set(data, forKey: templateKey)
                        saved = true
                    }
                }
                Spacer()
                Button("Reset layout", role: .destructive) { reset = true }
            }
            Text(
                "Reuse this style for future stories here. Photos, captions and edited values stay out of the template."
            ).font(.footnote)
            HStack {
                Button {
                    output(.copy)
                } label: {
                    Label("Copy", systemImage: "doc.on.doc")
                }
                Spacer()
                Button {
                    output(.save)
                } label: {
                    Label("Save to Photos", systemImage: "square.and.arrow.down")
                }
            }.buttonStyle(.bordered)
            if !notice.isEmpty { Text(notice).font(.footnote) }
        }
        .confirmationDialog("Remove saved layout and reset all components?", isPresented: $reset) {
            Button("Reset layout", role: .destructive) {
                design = StoryDesign()
                UserDefaults.standard.removeObject(forKey: templateKey)
                saved = false
            }
        }
    }
    private enum Destination { case copy, share, save }
    private func output(_ destination: Destination) {
        let renderer = ImageRenderer(content: artwork.environment(\.dynamicTypeSize, .large))
        renderer.proposedSize = ProposedViewSize(width: 360, height: 640)
        renderer.scale = 3
        renderer.isOpaque = !transparent
        guard let data = renderer.uiImage?.pngData() else {
            notice = "Unable to draw this story."
            return
        }
        notice = ""
        switch destination {
        case .copy:
            UIPasteboard.general.setData(data, forPasteboardType: UTType.png.identifier)
            notice = "Copied. Paste into your story editor."
        case .share:
            do {
                let url = FileManager.default.temporaryDirectory.appendingPathComponent(
                    "PurlBloom-\(UUID().uuidString).png")
                try data.write(to: url, options: [.atomic, .completeFileProtection])
                share = StoryExport(url: url)
            } catch { notice = error.localizedDescription }
        case .save:
            exporting = true
            Task { @MainActor in
                defer { exporting = false }
                let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
                guard status == .authorized || status == .limited else {
                    notice = "Allow Maison Faun to add to Photos or use Share."
                    return
                }
                do {
                    try await PHPhotoLibrary.shared().performChanges {
                        let request = PHAssetCreationRequest.forAsset()
                        request.addResource(with: .photo, data: data, options: nil)
                    }
                    notice = "Added to Photos."
                } catch { notice = error.localizedDescription }
            }
        }
    }
}

private struct StoryExport: Identifiable {
    let id = UUID()
    let url: URL
}
private struct StoryShare: UIViewControllerRepresentable {
    var url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        let view = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        let file = url
        view.completionWithItemsHandler = { _, _, _, _ in try? FileManager.default.removeItem(at: file) }
        return view
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct StoryArtwork: View {
    let title: String
    let period: String
    let duration: String
    let rows: Int
    let days: Int
    let background: UIImage?
    let transparent: Bool
    let fawn: Bool
    init(
        title: String, period: String, duration: String, rows: Int, days: Int, background: UIImage?, transparent: Bool,
        fawn: Bool
    ) {
        self.title = title
        self.period = period
        self.duration = duration
        self.rows = rows
        self.days = days
        self.background = background
        self.transparent = transparent
        self.fawn = fawn
    }
    fileprivate var design = StoryDesign()
    fileprivate var selection: StoryPart? = nil
    fileprivate var choose: ((StoryPart) -> Void)? = nil
    fileprivate var move: ((StoryPart, CGPoint, CGSize) -> Void)? = nil

    fileprivate func value(_ part: StoryPart) -> String {
        switch part {
        case .title: return title
        case .period: return period.uppercased()
        case .time: return duration
        case .label: return "TIME KNITTING"
        case .rows: return String(rows)
        case .days: return String(days)
        case .signature: return "Atelier de Maison Faun"
        case .caption: return "Your caption"
        default: return ""
        }
    }
    fileprivate func unit(_ part: StoryPart) -> String {
        part == .rows ? (rows == 1 ? "ROW" : "ROWS") : (days == 1 ? "DAY" : "DAYS")
    }
    var body: some View {
        ZStack {
            if !transparent {
                Group {
                    if let background {
                        Image(uiImage: background).resizable().scaledToFill()
                    } else {
                        Image("Garden").resizable().scaledToFill()
                    }
                }.frame(width: 360, height: 640).clipped()
                LinearGradient(
                    colors: [
                        .black.opacity(design.shade * 0.22),
                        Color(chartHex: "311B2D").opacity(design.shade),
                        Color(chartHex: "362030").opacity(design.shade * 0.87),
                    ],
                    startPoint: .top, endPoint: .bottom)
            }
            ForEach(design.order, id: \.self) { part in
                if design[part].visible && (part != .deer || fawn) {
                    StoryLayer(
                        part: part, item: design[part], value: value(part), unit: unit(part),
                        shadow: design.shadow, selected: selection == part, choose: choose, move: move)
                }
            }
        }.frame(width: 360, height: 640).clipped().environment(\.dynamicTypeSize, .large)
    }
}

// Position the measured content, keeping its bounds inside the exported portrait.
private struct StoryPlacement: Layout {
    let point: CGPoint
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: 360, height: 640)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let offer = ProposedViewSize(width: 344, height: 596)
        for view in subviews {
            let size = view.sizeThatFits(offer)
            let x = min(356 - size.width / 2, max(4 + size.width / 2, point.x))
            let y = min(636 - size.height / 2, max(4 + size.height / 2, point.y))
            view.place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + y), anchor: .center, proposal: offer)
        }
    }
}
private struct StoryLayer: View {
    let part: StoryPart
    let item: StoryItem
    let value: String
    let unit: String
    let shadow: Bool
    let selected: Bool
    let choose: ((StoryPart) -> Void)?
    let move: ((StoryPart, CGPoint, CGSize) -> Void)?
    @State private var origin: CGPoint?
    @State private var measured = CGSize.zero
    private var font: Font {
        switch item.font {
        case "Ballet": return .custom("Ballet28pt-Regular", fixedSize: item.size)
        case "Gaegu": return .custom("Gaegu-Regular", fixedSize: item.size)
        case "Serif": return .system(size: item.size, design: .serif)
        default: return .system(size: item.size, weight: .bold, design: .rounded)
        }
    }
    @ViewBuilder private var component: some View {
        switch part {
        case .ribbon:
            Ribbon().stroke(style: StrokeStyle(lineWidth: item.size / 24, lineCap: .round))
                .frame(width: item.size, height: item.size * 0.6)
        case .line: Capsule().frame(width: item.size, height: max(1, item.size / 90))
        case .deer: FawnArt().frame(width: item.size, height: item.size)
        case .heart:
            Image(systemName: "heart.fill").resizable().scaledToFit().frame(width: item.size, height: item.size)
        default:
            VStack(spacing: 3) {
                Text(verbatim: item.wording.isEmpty ? value : item.wording)
                    .font(font).lineLimit(part == .time ? 1 : 3).minimumScaleFactor(0.2)
                    .padding(.horizontal, item.font == "Ballet" ? min(34, item.size * 0.5) : 0)
                if part == .rows || part == .days {
                    Text(verbatim: item.subtitle.isEmpty ? unit : item.subtitle)
                        .font(.system(size: max(9, item.size * 0.38), weight: .semibold))
                        .tracking(1.4).lineLimit(1).minimumScaleFactor(0.4)
                }
            }.multilineTextAlignment(.center)
        }
    }
    var body: some View {
        StoryPlacement(point: CGPoint(x: item.x, y: item.y)) {
            component.foregroundStyle(Color(chartHex: item.ink))
                .shadow(color: Color(chartHex: "3A142B").opacity(shadow ? 0.55 : 0), radius: 4, y: 2)
                .opacity(item.opacity)
                .padding(5)
                .frame(minWidth: 38, minHeight: 28)
                .overlay {
                    if selected {
                        RoundedRectangle(cornerRadius: 8).stroke(
                            .white, style: StrokeStyle(lineWidth: 1.5, dash: [5, 3])
                        )
                        .shadow(radius: 1)
                    }
                }
                .background {
                    if choose != nil {
                        GeometryReader { proxy in
                            Color.clear.onChange(of: proxy.size, initial: true) { _, size in measured = size }
                        }
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture { choose?(part) }
                .gesture(
                    DragGesture(minimumDistance: 2, coordinateSpace: .global)
                        .onChanged { event in
                            let start =
                                origin
                                ?? CGPoint(
                                    x: min(356 - measured.width / 2, max(4 + measured.width / 2, item.x)),
                                    y: min(636 - measured.height / 2, max(4 + measured.height / 2, item.y)))
                            origin = start
                            move?(part, start, event.translation)
                        }.onEnded { _ in origin = nil }
                )
                .accessibilityLabel(part.rawValue)
                .allowsHitTesting(choose != nil)
        }
    }
}

private enum StoryPart: String, CaseIterable, Codable {
    case ribbon = "Bow"
    case title = "Title"
    case period = "Period"
    case time = "Time"
    case label = "Time label"
    case rows = "Rows"
    case heart = "Heart"
    case days = "Days"
    case line = "Divider"
    case deer = "Fawn"
    case signature = "Signature"
    case caption = "Caption"
    var text: Bool { ![Self.ribbon, .heart, .line, .deer].contains(self) }
    var initial: StoryItem {
        switch self {
        case .ribbon: return StoryItem(y: 92, size: 44)
        case .title: return StoryItem(y: 154, size: 34, font: "Ballet")
        case .period: return StoryItem(y: 204, size: 12)
        case .time: return StoryItem(y: 265, size: 68)
        case .label: return StoryItem(y: 321, size: 12)
        case .rows: return StoryItem(x: 111, y: 374, size: 29)
        case .heart: return StoryItem(y: 374, size: 16)
        case .days: return StoryItem(x: 249, y: 374, size: 29)
        case .line: return StoryItem(y: 420, size: 126)
        case .deer: return StoryItem(y: 476, size: 75)
        case .signature: return StoryItem(y: 554, size: 27, font: "Ballet")
        case .caption: return StoryItem(y: 606, size: 22, font: "Gaegu", visible: false)
        }
    }
}
private struct StoryItem: Codable {
    var x: CGFloat = 180
    var y: CGFloat
    var size: CGFloat
    var font = "Rounded"
    var visible = true
    var ink = "FFDAE7"
    var opacity = 1.0
    var wording = ""
    var subtitle = ""
}
private struct StoryDesign: Codable {
    var items = Dictionary(uniqueKeysWithValues: StoryPart.allCases.map { ($0, $0.initial) })
    var shade = 0.55
    var shadow = true
    var order = StoryPart.allCases
    subscript(_ part: StoryPart) -> StoryItem {
        get { items[part] ?? part.initial }
        set { items[part] = newValue }
    }
    mutating func move(_ part: StoryPart, from origin: CGPoint, by translation: CGSize, zoom: CGFloat) {
        guard zoom > 0 else { return }
        self[part].x = min(360, max(0, origin.x + translation.width / zoom))
        self[part].y = min(640, max(0, origin.y + translation.height / zoom))
    }
    func template() -> Self {
        var copy = self
        for part in StoryPart.allCases {
            copy[part].wording = ""
            copy[part].subtitle = ""
            if part == .caption { copy[part].visible = false }
        }
        return copy
    }
}
