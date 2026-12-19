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
    @State private var showFawn = true
    @State private var exporting = false
    @State private var snapshot = Date()

    private var project: KnittingProject? { projectID.flatMap { store.project($0) } }
    private var artwork: StoryArtwork {
        let p = project
        let events = (store.data.rowEvents ?? []).filter { $0.projectID == projectID }
        let allRows = max(0, events.isEmpty ? (p?.rowCounter?.value ?? 0) : events.reduce(0) { $0 + $1.delta })
        let days = projectID.map { store.data.activeDays(projectID: $0, now: snapshot) } ?? 0
        return StoryArtwork(
            title: p?.name ?? "My knitting", period: report?.label ?? "Project total",
            duration: report?.duration ?? ActivityReport.duration(p?.clock.elapsed(at: snapshot) ?? 0),
            rows: report?.rows ?? allRows, days: report?.days ?? days,
            background: transparent ? nil : custom, transparent: transparent, fawn: showFawn)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 17) {
                    GeometryReader { view in
                        let factor = min(view.size.width / 360, view.size.height / 640)
                        ZStack {
                            if transparent { Color(chartHex: "63505C") }
                            artwork.scaleEffect(factor).frame(width: 360 * factor, height: 640 * factor)
                        }
                        .frame(width: 360 * factor, height: 640 * factor)
                        .clipShape(RoundedRectangle(cornerRadius: 18))
                        .frame(maxWidth: .infinity)
                    }.frame(height: 416)
                    Toggle("Transparent overlay", isOn: $transparent)
                    Toggle("Include fawn", isOn: $showFawn)
                    if !transparent {
                        HStack {
                            PhotosPicker(selection: $photo, matching: .images) {
                                Label("Choose photo", systemImage: "photo")
                            }
                            Spacer()
                            Button("Use garden") { custom = nil }
                        }
                    }
                    Text(
                        transparent
                            ? "Copy the transparent PNG to paste over your story. The grey background is for preview only."
                            : "Save a portrait image, then add it to Stories from Photos."
                    ).font(.custom("Gaegu-Regular", size: 16, relativeTo: .footnote)).foregroundStyle(.secondary)
                    HStack {
                        Button {
                            output(.copy)
                        } label: {
                            Label("Copy", systemImage: "doc.on.doc").frame(maxWidth: .infinity)
                        }.buttonStyle(.bordered)
                        Button {
                            output(.share)
                        } label: {
                            Label("Share", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                        }.buttonStyle(.bordered)
                    }
                    Button {
                        output(.save)
                    } label: {
                        Label("Save to Photos", systemImage: "square.and.arrow.down").frame(maxWidth: .infinity)
                    }.buttonStyle(PurlPrimaryButtonStyle())
                    if !notice.isEmpty { Text(notice).font(.custom("Gaegu-Regular", size: 16, relativeTo: .footnote)).multilineTextAlignment(.center) }
                }.disabled(exporting).padding(20)
            }.background(PurlTheme.background)
                .navigationTitle("My knitting story").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
                .onAppear {
                    if !standalone {
                        standalone = true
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
                .sheet(item: $share) { item in StoryShare(url: item.url) }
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
                        Color.black.opacity(0.12), Color(chartHex: "311B2D").opacity(0.59),
                        Color(chartHex: "362030").opacity(0.48),
                    ], startPoint: .top, endPoint: .bottom)
            }
            VStack(spacing: 16) {
                Ribbon().stroke(style: StrokeStyle(lineWidth: 1.7, lineCap: .round)).frame(width: 42, height: 26)
                Text(title).font(.custom("Ballet28pt-Regular", size: 34)).lineLimit(2).minimumScaleFactor(0.54)
                Text(period.uppercased()).font(.system(size: 10, weight: .bold, design: .rounded)).tracking(1.7)
                Text(duration).font(.system(size: 73, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(
                    0.53)
                Text("TIME KNITTING").font(.system(size: 11, weight: .bold, design: .rounded)).tracking(2.5)
                HStack(spacing: 34) {
                    stat(rows, "ROWS")
                    Image(systemName: "heart.fill").font(.custom("Gaegu-Regular", size: 15, relativeTo: .caption))
                    stat(days, days == 1 ? "DAY" : "DAYS")
                }.padding(.top, 6)
                Capsule().frame(width: 126, height: 1).opacity(0.8)
                if fawn { FawnArt().frame(width: 68, height: 68) }
                Text("Atelier de Maison Faun").font(.custom("Ballet28pt-Regular", size: 28))
            }.multilineTextAlignment(.center).frame(width: 315)
                .foregroundStyle(Color(chartHex: "FFDAE7"))
                .shadow(color: Color(chartHex: "3A142B").opacity(0.55), radius: 4, x: 0, y: 2)
        }.frame(width: 360, height: 640).clipped().environment(\.dynamicTypeSize, .large)
    }
    private func stat(_ value: Int, _ name: String) -> some View {
        VStack(spacing: 3) {
            Text(String(value)).font(.system(size: 28, weight: .bold, design: .rounded)).lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(name).font(.system(size: 10, weight: .semibold)).tracking(2)
        }
    }
}
