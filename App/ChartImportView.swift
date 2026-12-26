import PDFKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct ChartImportView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    var initialPDF: URL? = nil
    var use: (Data) throws -> Void
    @State private var importing = false
    @State private var image: UIImage?
    @State private var pdf: PDFDocument?
    @State private var page = 1
    @State private var crop = ChartCrop()
    @State private var status: String?
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Button("Choose PDF or image from Files", systemImage: "doc.badge.plus") { importing = true }
                        .buttonStyle(PurlPrimaryButtonStyle())
                    PhotoInput { bytes in try setImage(bytes) }
                    Text(
                        "PDF, JPG/JPEG, PNG, HEIC and other images supported by iOS. For animated or multi-frame images, the first frame is used."
                    ).font(.faun(15, relativeTo: .caption)).foregroundStyle(.secondary)
                    if let pdf {
                        Stepper("PDF page \(page) of \(pdf.pageCount)", value: $page, in: 1...max(1, pdf.pageCount))
                            .onChange(of: page) { _, _ in renderPage() }
                    }
                    if let image {
                        Text("Crop to the chart").font(.faunBold(27, relativeTo: .title2))
                        Text(
                            "Drag the pink rings to the outside edges of the stitch cells. Pinch to zoom in. Leave row numbers and the legend outside the crop."
                        ).font(.faun(18, relativeTo: .subheadline))
                        InteractiveChartCrop(image: image, crop: $crop).frame(height: 425)
                        Button("Reset crop") { crop = ChartCrop() }
                        Button("Use cropped chart", systemImage: "crop") {
                            do {
                                guard let cg = image.cgImage else {
                                    throw PurlError.message("The image could not be cropped.")
                                }
                                let rect = CGRect(
                                    x: crop.left * Double(cg.width), y: crop.top * Double(cg.height),
                                    width: crop.width * Double(cg.width), height: crop.height * Double(cg.height)
                                ).integral
                                guard let clipped = cg.cropping(to: rect),
                                    let bytes = UIImage(cgImage: clipped).jpegData(compressionQuality: 0.98)
                                else { throw PurlError.message("Choose a larger crop.") }
                                try use(bytes)
                                dismiss()
                            } catch { status = error.localizedDescription }
                        }.buttonStyle(PurlPrimaryButtonStyle())
                    }
                    if let status { Text(status).font(.faun(16, relativeTo: .footnote)).foregroundStyle(.red) }
                }.padding(20)
            }.background(PurlTheme.background).navigationTitle("Import & crop chart").navigationBarTitleDisplayMode(
                .inline
            )
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf, .image]) { result in
                do {
                    let pattern = try store.importPatternFile(result.get())
                    if pattern.isPDF {
                        pdf = PDFDocument(url: AppStore.patternsDirectory.appendingPathComponent(pattern.filename))
                        page = 1
                        renderPage()
                    } else {
                        pdf = nil
                        image = MediaFiles.preview(pattern.filename, maxSize: 3000)
                        crop = ChartCrop()
                    }
                } catch { status = error.localizedDescription }
            }
            .onAppear {
                if let initialPDF {
                    pdf = PDFDocument(url: initialPDF)
                    renderPage()
                }
            }
        }
    }
    private func setImage(_ bytes: Data) throws {
        let pattern = try store.importPatternImage(bytes, title: "Chart photo")
        image = MediaFiles.preview(pattern.filename, maxSize: 3000)
        pdf = nil
        crop = ChartCrop()
    }
    private func renderPage() {
        guard let source = pdf?.page(at: page - 1) else {
            status = "This PDF page could not be opened."
            return
        }
        let bounds = source.bounds(for: .mediaBox)
        let scale = 3000 / max(1, max(bounds.width, bounds.height))
        image = source.thumbnail(of: CGSize(width: bounds.width * scale, height: bounds.height * scale), for: .mediaBox)
        crop = ChartCrop()
    }
}

@MainActor
extension MediaFiles {
    static func raster(_ image: UIImage) throws -> ChartRaster {
        guard let cg = image.cgImage else { throw PurlError.message("The chart image could not be read.") }
        return try PDFScanner.raster(cg)
    }
}

struct GridLines: View {
    let rows: Int
    let columns: Int
    var body: some View {
        Canvas { context, size in
            var lines = Path()
            for i in 1..<columns {
                let x = size.width * CGFloat(i) / CGFloat(columns)
                lines.move(to: CGPoint(x: x, y: 0))
                lines.addLine(to: CGPoint(x: x, y: size.height))
            }
            for i in 1..<rows {
                let y = size.height * CGFloat(i) / CGFloat(rows)
                lines.move(to: CGPoint(x: 0, y: y))
                lines.addLine(to: CGPoint(x: size.width, y: y))
            }
            context.stroke(lines, with: .color(Color(chartHex: "D34571").opacity(0.78)), lineWidth: 1.1)
        }.overlay(Rectangle().strokeBorder(Color(chartHex: "BD3B63"), lineWidth: 2.5))
            .allowsHitTesting(false)
    }
}
