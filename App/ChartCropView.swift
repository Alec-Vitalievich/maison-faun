import SwiftUI
import UIKit

/// Lines up a chart’s frame with its picture. Pinch or use the buttons to zoom, and drag to move around.
@MainActor
struct InteractiveChartCrop: View {
    let image: UIImage
    @Binding var crop: ChartCrop
    var rows: Int = 1
    var columns: Int = 1
    @State private var link = CropLink()

    var body: some View {
        VStack(spacing: 4) {
            CropCanvas(image: image, crop: $crop, rows: rows, columns: columns, link: link)
            // One size for all three labels, small enough to fit.
            ViewThatFits(in: .horizontal) {
                ForEach([17, 15.5, 14, 12.5, 11, 9.5], id: \.self) { buttons(size: $0) }
            }
            .frame(minHeight: 44).foregroundStyle(Color(chartHex: "8F2F50"))
            // These sit in forms, where a plain row would press every button at once.
            .buttonStyle(.borderless)
            .padding(.horizontal, 6).background(.white, in: RoundedRectangle(cornerRadius: 12))
        }
    }
    private func buttons(size: CGFloat) -> some View {
        HStack(spacing: 2) {
            Button { link.view?.scale(by: 1 / 1.6) } label: {
                Image(systemName: "minus.magnifyingglass").frame(width: 42, height: 44).contentShape(Rectangle())
            }.accessibilityLabel("Zoom out")
            Button { link.view?.scale(by: 1.6) } label: {
                Image(systemName: "plus.magnifyingglass").frame(width: 42, height: 44).contentShape(Rectangle())
            }.accessibilityLabel("Zoom in")
            Spacer(minLength: 8)
            Button("Top left") { link.view?.show(topLeft: true) }.accessibilityLabel("Zoom to the top left corner")
            Spacer(minLength: 8)
            Button("Bottom right") { link.view?.show(topLeft: false) }
                .accessibilityLabel("Zoom to the bottom right corner")
            Spacer(minLength: 8)
            Button("Whole page") { link.view?.showAll() }
        }
        .font(.faunBold(size, relativeTo: .subheadline)).lineLimit(1).minimumScaleFactor(0.6)
    }
}

/// Adjusts a chart that is already on the knitting desk.
@MainActor
struct ChartAdjustView: View {
    @Environment(\.dismiss) private var dismiss
    let chart: KnittingChart
    /// Returns false when the change couldn’t be saved.
    let save: (ChartCrop) -> Bool
    @State private var crop: ChartCrop
    @State private var image: UIImage?
    @State private var loaded = false

    init(chart: KnittingChart, save: @escaping (ChartCrop) -> Bool) {
        self.chart = chart
        self.save = save
        _crop = State(initialValue: chart.crop)
    }
    var body: some View {
        NavigationStack {
            Group {
                if let image {
                    VStack {
                        Text(
                            "Drag the rings to the outer grid lines. Pinch to zoom in, or tap a corner to go to it. Leave out headings and row numbers."
                        )
                        InteractiveChartCrop(image: image, crop: $crop, rows: chart.rows, columns: chart.columns)
                    }.padding()
                } else if loaded {
                    Text("Chart image unavailable. Check the original PDF.").padding()
                } else {
                    ProgressView()
                }
            }
            .navigationTitle("Adjust chart").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { if save(crop) { dismiss() } }.disabled(image == nil)
                }
            }
        }
        // Dragging the picture down shouldn’t close the page.
        .interactiveDismissDisabled()
        .task {
            if let file = chart.imageFilename { image = MediaFiles.preview(file, maxSize: 3000) }
            loaded = true
        }
    }
}

/// Lets the buttons reach the picture.
@MainActor
private final class CropLink {
    weak var view: CropView?
}

@MainActor
private struct CropCanvas: UIViewRepresentable {
    let image: UIImage
    @Binding var crop: ChartCrop
    let rows: Int
    let columns: Int
    let link: CropLink
    func makeUIView(context: Context) -> CropView { CropView(frame: .zero) }
    func updateUIView(_ view: CropView, context: Context) {
        link.view = view
        view.changed = { crop = $0 }
        view.isUserInteractionEnabled = context.environment.isEnabled
        view.configure(image, crop: crop, rows: rows, columns: columns)
    }
}

/// The picture scrolls and zooms. The frame and its rings are drawn on top, so they stay the same size.
@MainActor
private final class CropView: UIView, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    var changed: (ChartCrop) -> Void = { _ in }
    private let scroll = UIScrollView()
    private let picture = UIImageView()
    private let lines = CAShapeLayer()
    private let frameLine = CAShapeLayer()
    private let first = CropRing()
    private let last = CropRing()
    private var crop = ChartCrop()
    private var rows = 1
    private var columns = 1
    private var laidOut = CGSize.zero
    private var grab = CGPoint.zero
    /// Room around the picture, so a ring on its edge is easy to hold.
    private let margin: CGFloat = 20

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        backgroundColor = .white
        scroll.delegate = self
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.showsVerticalScrollIndicator = false
        scroll.showsHorizontalScrollIndicator = false
        picture.contentMode = .scaleToFill
        scroll.addSubview(picture)
        addSubview(scroll)
        for (layer, hex, width) in [(lines, "D34571", 1.1), (frameLine, "BD3B63", 2.5)] {
            layer.fillColor = nil
            layer.strokeColor = UIColor(Color(chartHex: hex)).cgColor
            layer.lineWidth = width
            self.layer.addSublayer(layer)
        }
        lines.opacity = 0.75
        for (ring, name) in [(first, "Top left corner"), (last, "Bottom right corner")] {
            ring.accessibilityLabel = name
            // Starts at once, so the page around it doesn’t scroll instead.
            let hold = UILongPressGestureRecognizer(target: self, action: #selector(drag))
            hold.minimumPressDuration = 0
            hold.delegate = self
            ring.addGestureRecognizer(hold)
            addSubview(ring)
        }
    }
    required init?(coder: NSCoder) { nil }

    func configure(_ image: UIImage, crop: ChartCrop, rows: Int, columns: Int) {
        if picture.image !== image {
            // The same page can be read again as a new image. Only a different one starts from the beginning.
            if picture.image?.size != image.size { laidOut = .zero }
            picture.image = image
            setNeedsLayout()
        }
        self.crop = crop
        self.rows = rows
        self.columns = columns
        redraw()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let size = picture.image?.size, size.width > 0, size.height > 0, bounds.width > 60, bounds.height > 60,
            laidOut != bounds.size
        else { return }
        laidOut = bounds.size
        scroll.frame = bounds
        scroll.minimumZoomScale = 0.001
        scroll.maximumZoomScale = 100
        scroll.zoomScale = 1
        picture.frame = CGRect(origin: .zero, size: size)
        scroll.contentSize = size
        let fit = min((bounds.width - margin * 2) / size.width, (bounds.height - margin * 2) / size.height)
        scroll.minimumZoomScale = fit
        scroll.maximumZoomScale = fit * 12
        scroll.zoomScale = fit
        centre()
        scroll.contentOffset = CGPoint(x: -scroll.contentInset.left, y: -scroll.contentInset.top)
        redraw()
    }
    private func centre() {
        let x = max(margin, (bounds.width - picture.frame.width) / 2)
        let y = max(margin, (bounds.height - picture.frame.height) / 2)
        let insets = UIEdgeInsets(top: y, left: x, bottom: y, right: x)
        if scroll.contentInset != insets { scroll.contentInset = insets }
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { picture }
    func scrollViewDidScroll(_ scrollView: UIScrollView) { redraw() }
    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        centre()
        redraw()
    }

    func scale(by factor: CGFloat) {
        let middle = CGPoint(
            x: (scroll.contentOffset.x + bounds.width / 2) / scroll.zoomScale,
            y: (scroll.contentOffset.y + bounds.height / 2) / scroll.zoomScale)
        zoom(to: scroll.zoomScale * factor, around: middle)
    }
    /// Close enough to see single stitches around a corner.
    func show(topLeft: Bool) {
        guard let size = picture.image?.size else { return }
        let cell = min(
            size.width * crop.width / CGFloat(max(1, columns)), size.height * crop.height / CGFloat(max(1, rows)))
        let close = columns > 1 || rows > 1 ? 34 / max(cell, 0.01) : scroll.minimumZoomScale * 5
        let target = corner(topLeft: topLeft)
        zoom(
            to: max(scroll.minimumZoomScale * 2, close),
            around: CGPoint(x: target.x * size.width, y: target.y * size.height))
    }
    func showAll() { scroll.setZoomScale(scroll.minimumZoomScale, animated: true) }
    private func zoom(to scale: CGFloat, around point: CGPoint) {
        let next = min(scroll.maximumZoomScale, max(scroll.minimumZoomScale, scale))
        let size = CGSize(width: bounds.width / next, height: bounds.height / next)
        scroll.zoom(
            to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height),
            animated: true)
    }

    private func corner(topLeft: Bool) -> CGPoint {
        topLeft ? CGPoint(x: crop.left, y: crop.top) : CGPoint(x: crop.left + crop.width, y: crop.top + crop.height)
    }
    /// Where a part of the picture is on the screen.
    private func place(_ point: CGPoint) -> CGPoint {
        CGPoint(
            x: point.x * picture.frame.width - scroll.contentOffset.x,
            y: point.y * picture.frame.height - scroll.contentOffset.y)
    }
    private func redraw() {
        guard laidOut != .zero, picture.frame.width > 0 else { return }
        let a = place(corner(topLeft: true)), b = place(corner(topLeft: false))
        let path = CGMutablePath()
        let seen = bounds.insetBy(dx: -2, dy: -2)
        let top = max(a.y, seen.minY), bottom = min(b.y, seen.maxY)
        let left = max(a.x, seen.minX), right = min(b.x, seen.maxX)
        if top < bottom && left < right {
            for i in stride(from: 1, to: columns, by: 1) {
                let x = a.x + (b.x - a.x) * CGFloat(i) / CGFloat(columns)
                guard x > seen.minX, x < seen.maxX else { continue }
                path.move(to: CGPoint(x: x, y: top))
                path.addLine(to: CGPoint(x: x, y: bottom))
            }
            for i in stride(from: 1, to: rows, by: 1) {
                let y = a.y + (b.y - a.y) * CGFloat(i) / CGFloat(rows)
                guard y > seen.minY, y < seen.maxY else { continue }
                path.move(to: CGPoint(x: left, y: y))
                path.addLine(to: CGPoint(x: right, y: y))
            }
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        lines.path = path
        frameLine.path = CGPath(rect: CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y), transform: nil)
        CATransaction.commit()
        first.center = a
        last.center = b
    }

    /// The ring keeps its distance from the finger, so it doesn’t jump. A drag inside a list can start a moment
    /// late, so this uses where the finger first touched.
    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if let ring = gesture.view {
            let finger = touch.location(in: self)
            grab = CGPoint(x: ring.center.x - finger.x, y: ring.center.y - finger.y)
        }
        return true
    }
    @objc private func drag(_ hold: UILongPressGestureRecognizer) {
        guard let ring = hold.view, picture.frame.width > 0, picture.frame.height > 0 else { return }
        let finger = hold.location(in: self)
        switch hold.state {
        case .began, .changed:
            let x = min(bounds.maxX, max(bounds.minX, finger.x + grab.x))
            let y = min(bounds.maxY, max(bounds.minY, finger.y + grab.y))
            let nx = Double(min(1, max(0, (x + scroll.contentOffset.x) / picture.frame.width)))
            let ny = Double(min(1, max(0, (y + scroll.contentOffset.y) / picture.frame.height)))
            if ring === first {
                let right = crop.left + crop.width
                let bottom = crop.top + crop.height
                let left = max(0, min(right - 0.008, nx))
                let top = max(0, min(bottom - 0.008, ny))
                crop = ChartCrop(left: left, top: top, width: right - left, height: bottom - top)
            } else {
                crop.width = min(1 - crop.left, max(0.008, nx - crop.left))
                crop.height = min(1 - crop.top, max(0.008, ny - crop.top))
            }
            redraw()
            changed(crop)
        default: break
        }
    }
}

/// Clear in the middle, so the corner of the grid shows through.
@MainActor
private final class CropRing: UIView {
    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 48, height: 48))
        for (width, color) in [(7.0, UIColor.white), (4.0, UIColor(Color(chartHex: "BD3B63")))] {
            let ring = CAShapeLayer()
            ring.path = CGPath(ellipseIn: bounds.insetBy(dx: 12, dy: 12), transform: nil)
            ring.fillColor = nil
            ring.strokeColor = color.cgColor
            ring.lineWidth = width
            layer.addSublayer(ring)
        }
        isAccessibilityElement = true
        accessibilityHint = "Drag to the outer grid line."
    }
    required init?(coder: NSCoder) { nil }
}
