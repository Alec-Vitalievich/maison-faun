import SwiftUI
import UIKit

/// A real zoomable scroll view. Pinch and pan the source image without
/// scaling the outline down to a hairline or baking marks into the original.
@MainActor
struct ChartWindow: View {
    let chart: KnittingChart
    var height: CGFloat = 265
    /// Nothing was found inside the saved frame, so the whole page is shown without a row marker.
    @State private var wholePage = false
    @State private var photo: UIImage?
    @State private var loaded = false
    @State private var size = 22.0
    @State private var zoom = ChartZoom()
    private var room: CGFloat { max(95, height - 48) }

    var body: some View {
        VStack(spacing: 0) {
            if let photo {
                TrackedImage(image: photo, chart: chart, marked: !wholePage, zoom: zoom)
                    .frame(height: wholePage ? room : min(max(95, CGFloat(chart.rows) * 29), room))
                    .accessibilityLabel(
                        wholePage
                            ? "Pattern page" : chart.finished
                                ? "Chart finished" : "Chart row \(chart.currentRow) of \(chart.rows). Pinch to zoom.")
                if wholePage {
                    Text("Use Adjust chart to frame the grid. This is the whole page.").font(.caption)
                        .foregroundStyle(.black)
                }
                zoomButtons
            } else if chart.imageFilename == nil {
                ScrollView([.vertical, .horizontal]) {
                    ChartCanvas(chart: chart, cellSize: size, showImage: false, editing: false) { _, _ in }.padding(5)
                }.defaultScrollAnchor(.bottomTrailing).frame(height: min(height, CGFloat(chart.rows) * size + 12))
                    .pinchToZoom($size, in: 17...80)
                Slider(value: $size, in: 17...80).padding(.horizontal)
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
            wholePage = false
            loaded = false
            photo = nil
            if let name = chart.imageFilename, let raw = MediaFiles.preview(name, maxSize: 3000)?.cgImage {
                var c = chart.crop
                if chart.sourcePage != nil && chart.alignedOnDesk != true {
                    let place = Task.detached(priority: .userInitiated) { [chart] () -> ChartCrop? in
                        guard let page = try? PDFScanner.raster(raw) else { return chart.crop }
                        return ChartPlacement.locate(chart, in: page)
                    }
                    let found = await place.value
                    guard !Task.isCancelled else { return }
                    wholePage = found == nil
                    c = found ?? ChartCrop()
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

    private var zoomButtons: some View {
        HStack(spacing: 4) {
            Button { zoom.view?.scale(by: 1 / 1.5) } label: {
                Image(systemName: "minus.magnifyingglass").frame(width: 48, height: 44)
            }.accessibilityLabel("Zoom out")
            Button { zoom.view?.scale(by: 1.5) } label: {
                Image(systemName: "plus.magnifyingglass").frame(width: 48, height: 44)
            }.accessibilityLabel("Zoom in")
            Spacer()
            Button("Reset") { zoom.view?.resetView() }.padding(.horizontal, 12).frame(minHeight: 44)
                .accessibilityLabel("Reset zoom")
        }.buttonStyle(.plain).foregroundStyle(Color(chartHex: "8F2F50")).padding(.horizontal, 6)
    }
}

/// Lets the buttons under a chart reach its scroll view.
@MainActor
private final class ChartZoom {
    weak var view: RowScroll?
}

private struct PinchZoom: ViewModifier {
    @Binding var value: Double
    let range: ClosedRange<Double>
    @State private var start: Double?
    func body(content: Content) -> some View {
        content.simultaneousGesture(
            MagnifyGesture()
                .onChanged { pinch in
                    let from = start ?? value
                    start = from
                    value = min(range.upperBound, max(range.lowerBound, from * pinch.magnification))
                }
                .onEnded { _ in start = nil })
    }
}
extension View {
    /// Pinch a drawn chart to change the size of its cells.
    func pinchToZoom(_ value: Binding<Double>, in range: ClosedRange<Double>) -> some View {
        modifier(PinchZoom(value: value, range: range))
    }
}

@MainActor
private struct TrackedImage: UIViewRepresentable {
    let image: UIImage
    let chart: KnittingChart
    let marked: Bool
    let zoom: ChartZoom
    func makeUIView(context: Context) -> RowScroll { RowScroll(frame: .zero) }
    func updateUIView(_ view: RowScroll, context: Context) {
        zoom.view = view
        view.configure(image, chart: chart, marked: marked)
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
    private var marked = true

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

    func configure(_ image: UIImage, chart: KnittingChart, marked: Bool) {
        self.marked = marked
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
    /// Keeps the marked row in the middle while it is on screen, or whatever you have moved to.
    func scale(by factor: CGFloat) {
        let next = min(maximumZoomScale, max(minimumZoomScale, zoomScale * factor))
        guard next != zoomScale, zoomScale > 0 else { return }
        let seen = CGRect(
            x: contentOffset.x / zoomScale, y: contentOffset.y / zoomScale, width: bounds.width / zoomScale,
            height: bounds.height / zoomScale)
        let y = !ring.isHidden && ring.frame.intersects(seen) ? ring.frame.midY : seen.midY
        let size = CGSize(width: bounds.width / next, height: bounds.height / next)
        zoom(
            to: CGRect(x: seen.midX - size.width / 2, y: y - size.height / 2, width: size.width, height: size.height),
            animated: true)
    }
    @objc func resetView() {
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
            let readable = marked ? 23 * CGFloat(chart.rows) / image.size.height : fit
            minimumZoomScale = min(fit, readable)
            maximumZoomScale = max(fit, readable) * 5
            zoomScale = max(fit, readable)
            follow = true
        }
        let row = image.size.height / CGFloat(chart.rows)
        let y = image.size.height - row * CGFloat(chart.currentRow)
        let top = chart.finished ? 0 : y + row
        done.frame = CGRect(x: 0, y: top, width: image.size.width, height: max(0, image.size.height - top))
        ring.isHidden = chart.finished || !marked
        done.isHidden = !marked
        ring.frame = CGRect(x: 0, y: y, width: image.size.width, height: row)
        styleRing()
        if follow {
            follow = false
            guard marked else {
                contentOffset = CGPoint(x: -contentInset.left, y: -contentInset.top)
                return
            }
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
