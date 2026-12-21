import SwiftUI
import UIKit

/// A real zoomable scroll view. Pinch and pan the source image without
/// scaling the outline down to a hairline or baking marks into the original.
@MainActor
struct ChartWindow: View {
    let chart: KnittingChart
    var height: CGFloat = 265
    @State private var uncertain = false
    @State private var photo: UIImage?
    @State private var loaded = false
    @State private var size = 22.0

    var body: some View {
        Group {
            if let photo {
                let natural = max(95, CGFloat(chart.rows) * 29)
                if uncertain {
                    Image(uiImage: photo).resizable().scaledToFit().frame(height: min(height, 340))
                    Text("Check the grid with Adjust chart. Showing the full page.").font(.caption).foregroundStyle(.black)
                } else {
                TrackedImage(image: photo, chart: chart)
                    .frame(height: min(natural, height))
                    .accessibilityLabel(
                        chart.finished
                            ? "Chart finished" : "Chart row \(chart.currentRow) of \(chart.rows). Pinch to zoom.")
                }
            } else if chart.imageFilename == nil {
                ScrollView([.vertical, .horizontal]) {
                    ChartCanvas(chart: chart, cellSize: size, showImage: false, editing: false) { _, _ in }.padding(5)
                }.defaultScrollAnchor(.bottomTrailing).frame(height: min(height, CGFloat(chart.rows) * size + 12))
                Slider(value: $size, in: 17...55).padding(.horizontal)
            } else if loaded {
                Text("The chart image is missing. Open your original pattern.").foregroundStyle(.black).padding()
            } else {
                ProgressView().frame(height: 150)
            }
        }
        .frame(maxWidth: .infinity)
        .background(.white, in: RoundedRectangle(cornerRadius: 16))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .task(id: ChartKey(file: chart.imageFilename, crop: chart.crop, manual: chart.alignedOnDesk)) {
            uncertain = false
            loaded = false
            photo = nil
            if let name = chart.imageFilename, let raw = MediaFiles.preview(name, maxSize: 3000)?.cgImage {
                var c = chart.crop
                if chart.sourcePage != nil && chart.alignedOnDesk != true {
                    let saved = c
                    let rows = chart.rows
                    let columns = chart.columns
                    let result = await Task.detached(priority: .userInitiated) {
                        recoverGrid(raw, saved, rows, columns)
                    }.value
                    guard !Task.isCancelled else { return }
                    if let result { c = result }
                    else {
                        uncertain = true
                        c = ChartCrop()
                    }
                }
                let w = CGFloat(raw.width)
                let h = CGFloat(raw.height)
                let rect = CGRect(x: c.left * w, y: c.top * h, width: c.width * w, height: c.height * h).insetBy(
                    dx: -1, dy: -1
                ).integral
                if let piece = raw.cropping(to: rect.intersection(CGRect(x: 0, y: 0, width: w, height: h))) { photo = UIImage(cgImage: piece) }
            }
            loaded = true
        }
    }
}

@MainActor
private struct TrackedImage: UIViewRepresentable {
    let image: UIImage
    let chart: KnittingChart
    func makeUIView(context: Context) -> RowScroll { RowScroll(frame: .zero) }
    func updateUIView(_ view: RowScroll, context: Context) {
        view.configure(image, chart: chart)
    }
}

@MainActor
private final class RowScroll: UIScrollView, UIScrollViewDelegate {
    private let page = UIImageView()
    private let done = UIView()
    private let ring = UIView()
    private var grid: KnittingChart?
    private var lastSize = CGSize.zero
    private var follow = true

    override init(frame: CGRect) {
        super.init(frame: frame)
        delegate = self
        backgroundColor = .white
        contentInsetAdjustmentBehavior = .never
        page.contentMode = .scaleToFill
        addSubview(page)
        page.addSubview(done)
        page.addSubview(ring)
        done.backgroundColor = UIColor(red: 0.60, green: 0.78, blue: 0.68, alpha: 0.48)
        ring.layer.borderColor = UIColor(red: 0.76, green: 0.20, blue: 0.39, alpha: 1).cgColor
        ring.backgroundColor = UIColor(red: 1, green: 0.80, blue: 0.87, alpha: 0.14)
        ring.layer.shadowOpacity = 0.6
        ring.layer.shadowRadius = 1.5
        ring.layer.shadowOffset = .zero
        ring.layer.shadowColor = UIColor.white.cgColor
        let tap = UITapGestureRecognizer(target: self, action: #selector(resetView))
        tap.numberOfTapsRequired = 2
        addGestureRecognizer(tap)
    }
    required init?(coder: NSCoder) { nil }

    func configure(_ image: UIImage, chart: KnittingChart) {
        let replacement = page.image !== image || grid?.id != chart.id
        follow =
            follow || replacement || grid?.currentRow != chart.currentRow || grid?.repeatNumber != chart.repeatNumber
            || grid?.finished != chart.finished
        grid = chart
        if replacement {
            page.image = image
            lastSize = .zero
        }
        setNeedsLayout()
    }
    @objc private func resetView() {
        lastSize = .zero
        follow = true
        setNeedsLayout()
    }
    func viewForZooming(in scrollView: UIScrollView) -> UIView? { page }
    func scrollViewDidZoom(_ scrollView: UIScrollView) { styleRing() }
    private func styleRing() {
        ring.layer.borderWidth = min(3.5 / max(zoomScale, 0.01), ring.bounds.height * 0.23)
        ring.layer.cornerRadius = min(5 / max(zoomScale, 0.01), ring.bounds.height * 0.28)
        let x = max(7, (bounds.width - page.frame.width) / 2)
        let y = max(7, (bounds.height - page.frame.height) / 2)
        let insets = UIEdgeInsets(top: y, left: x, bottom: y, right: x)
        if contentInset != insets { contentInset = insets }
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        guard let chart = grid, let image = page.image, bounds.width > 25, bounds.height > 25 else { return }
        if lastSize != bounds.size {
            lastSize = bounds.size
            minimumZoomScale = 0.01
            maximumZoomScale = 25
            zoomScale = 1
            page.frame = CGRect(origin: .zero, size: image.size)
            contentSize = image.size
            let fit = (bounds.width - 16) / image.size.width
            let readable = 23 * CGFloat(chart.rows) / image.size.height
            minimumZoomScale = min(fit, readable)
            maximumZoomScale = max(fit, readable) * 5
            zoomScale = max(fit, readable)
            follow = true
        }
        let row = image.size.height / CGFloat(chart.rows)
        let y = image.size.height - row * CGFloat(chart.currentRow)
        let top = chart.finished ? 0 : y + row
        done.frame = CGRect(x: 0, y: top, width: image.size.width, height: max(0, image.size.height - top))
        ring.isHidden = chart.finished
        ring.frame = CGRect(x: 0, y: y, width: image.size.width, height: row)
        styleRing()
        if follow {
            follow = false
            let mid = (y + row / 2) * zoomScale - bounds.height / 2
            let right = max(-contentInset.left, contentSize.width - bounds.width + contentInset.right)
            let bottom = max(-contentInset.top, contentSize.height - bounds.height + contentInset.bottom)
            contentOffset = CGPoint(
                x: chart.rightToLeft ? right : -contentInset.left, y: min(bottom, max(-contentInset.top, mid)))
        }
    }
}

private struct ChartKey: Equatable {
    var file: String?
    var crop: ChartCrop
    var manual: Bool?
}

// A caption can contain plenty of dark pixels but leaves most of the crop empty.
// Never jump between two charts with identical dimensions.
private func recoverGrid(_ image: CGImage, _ saved: ChartCrop, _ rows: Int, _ columns: Int) -> ChartCrop? {
    guard let page = try? PDFScanner.raster(image),
          let area = try? page.cropped(saved) else { return saved }
    var occupied = Set<Int>()
    for y in 0..<area.height {
        for x in 0..<area.width where area.dark(x: x, y: y) {
            occupied.insert(4 * (y * 4 / area.height) + x * 4 / area.width)
            if occupied.count >= 7 { return saved }
        }
    }
    let candidates = GridFinder.find(page).filter { $0.rows == rows && $0.columns == columns }
    return candidates.count == 1 ? candidates[0].crop : nil
}
