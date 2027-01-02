import Foundation
import ImageIO
import PDFKit
import UIKit
import Vision

enum PDFScanner {
    /// Fixed pixels, independent of screen scale. The same renderer is used
    /// for detection, alignment and saving. Only one full page lives at a time.
    static func render(_ page: PDFPage, pixels: CGFloat = 2000) throws -> CGImage {
        guard let ref = page.pageRef else { throw PurlError.message("This page could not be read.") }
        let box = ref.getBoxRect(.mediaBox)
        let rotated = abs(Int(ref.rotationAngle)) % 180 != 0
        let size = rotated ? CGSize(width: box.height, height: box.width) : box.size
        guard size.width > 0, size.height > 0, size.width.isFinite, size.height.isFinite else {
            throw PurlError.message("Invalid page bounds.")
        }
        let scale = pixels / max(size.width, size.height)
        let width = max(1, Int((size.width * scale).rounded()))
        let height = max(1, Int((size.height * scale).rounded()))
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        guard
            let ctx = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw PurlError.message("Unable to render the pattern page.") }
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(rect)
        // getDrawingTransform shrinks a page to fit but never enlarges it, so fit it at its own size and scale the rest.
        ctx.scaleBy(x: CGFloat(width) / size.width, y: CGFloat(height) / size.height)
        ctx.concatenate(
            ref.getDrawingTransform(
                .mediaBox, rect: CGRect(origin: .zero, size: size), rotate: 0, preserveAspectRatio: true))
        ctx.drawPDFPage(ref)
        guard let image = ctx.makeImage() else { throw PurlError.message("Could not render the page.") }
        return image
    }

    static func raster(_ image: CGImage) throws -> ChartRaster {
        let w = image.width
        let h = image.height
        var bytes = [UInt8](repeating: 255, count: 4 * w * h)
        let ok = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard
                let context = CGContext(
                    data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8,
                    bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            let rect = CGRect(x: 0, y: 0, width: w, height: h)
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(rect)
            context.draw(image, in: rect)
            return true
        }
        guard ok else { throw PurlError.message("Unable to read chart pixels.") }
        return ChartRaster(width: w, height: h, rgba: bytes)
    }

    private static func recognise(_ image: CGImage) throws -> [LocatedText] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US"]
        request.usesLanguageCorrection = false
        request.customWords = [
            "k2tog", "ssk", "p2tog", "kfb", "M1L", "M1R", "yo", "rnd", "st", "sts", "RS", "WS", "colourwork", "ribbing",
            "yoke", "p1", "k1", "p2", "k2", "k2tbl", "p2tbl", "M1LP", "M1RP", "GSR", "BOR", "pm", "sm",
        ]
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        return (request.results ?? []).compactMap { result -> LocatedText? in
            guard let best = result.topCandidates(1).first else { return nil }
            let text = best.string
            let b = result.boundingBox
            return LocatedText(
                text: text, bounds: ChartCrop(left: b.minX, top: 1 - b.maxY, width: b.width, height: b.height),
                confidence: best.confidence)
        }
    }

    private static func retryImage(_ image: ChartRaster, page: PDFPage) throws -> CGImage {
        if let pixels = ReadingAudit.contrast(image),
           let provider = CGDataProvider(data: Data(pixels) as CFData),
           let result = CGImage(width: image.width, height: image.height, bitsPerComponent: 8,
                                bitsPerPixel: 8, bytesPerRow: image.width, space: CGColorSpaceCreateDeviceGray(),
                                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) {
            return result
        }
        return try render(page, pixels: 2400)
    }

    static func scan(
        url: URL, title: String, forceOCR: Bool,
        progress: @escaping @Sendable (Int, Int) -> Void
    ) throws -> PatternScan {
        guard let document = PDFDocument(url: url), !document.isLocked, (1...100).contains(document.pageCount) else {
            throw PurlError.message("Choose an unlocked PDF with 1–100 pages.")
        }
        var scan = PatternScan()
        for index in 0..<document.pageCount {
            try Task.checkCancellation()
            progress(index + 1, document.pageCount)
            try autoreleasepool {
                guard let page = document.page(at: index) else {
                    throw PurlError.message("Cannot read page \(index+1).")
                }
                let image = try render(page)
                let raster = try Self.raster(image)
                var grids = GridFinder.find(raster)
                let primaryCount = grids.count
                try Task.checkCancellation()
                let extracted = page.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let ocr = forceOCR || extracted.count < 30
                var lines = [LocatedText]()
                if ocr || !grids.isEmpty {
                    do { lines = try recognise(image) } catch {
                        scan.warnings.append("Text recognition failed on page \(index+1). Check the original.")
                    }
                }
                try Task.checkCancellation()
                if ocr && ReadingAudit.shouldRetry(lines) {
                    do {
                        let retry = try autoreleasepool {
                            try recognise(retryImage(raster, page: page))
                        }
                        try Task.checkCancellation()
                        if lines.isEmpty && !retry.isEmpty {
                            lines = retry
                            scan.warnings.append("Page \(index+1) was readable only on the second scan. Check it against the PDF.")
                            scan.reviews += ReadingAudit.checks(page: index+1, lines: lines, retry: [])
                        } else {
                            scan.reviews += ReadingAudit.checks(page: index+1, lines: lines, retry: retry)
                        }
                    } catch {
                        try Task.checkCancellation()
                        scan.reviews += ReadingAudit.checks(page: index+1, lines: lines, retry: [])
                        scan.warnings.append("Page \(index+1) could not be checked a second time. Verify the original.")
                    }
                }
                let text = ocr && !lines.isEmpty ? lines.map(\.text).joined(separator: "\n") : extracted
                if ReadingAudit.needsGridRetry(text: text, current: grids) {
                    let extras: [DetectedGrid] = autoreleasepool {
                        guard let small = try? render(page, pixels: 1400), let reduced = try? Self.raster(small) else { return [] }
                        return ReadingAudit.extraGrids(GridFinder.find(reduced), beside: grids)
                    }
                    grids += extras
                    try Task.checkCancellation()
                    if grids.isEmpty {
                        let faint: [DetectedGrid] = autoreleasepool {
                            guard let small = try? render(page, pixels: 1100), let reduced = try? Self.raster(small),
                                  let mask = ReadingAudit.paleGridMask(reduced) else { return [] }
                            return ReadingAudit.extraGrids(GridFinder.find(mask), beside: [])
                        }
                        grids += faint
                        try Task.checkCancellation()
                    }
                    if grids.count > primaryCount {
                        scan.warnings.append("Page \(index+1) needed a second chart scan. Check for missing charts and cut-off edges.")
                    }
                }
                if grids.count >= 4 && grids.filter({ $0.rows <= 5 || $0.columns <= 5 }).count * 2 >= grids.count {
                    scan.warnings.append("Page \(index+1) may contain chart fragments. Compare the outer borders with the PDF.")
                }
                let source = PatternPage(number: index + 1, text: text, usedOCR: ocr && !lines.isEmpty)
                scan.pages.append(source)
                var proposals = PatternPlan.proposals(
                    grids: grids, page: source, lines: lines, offset: scan.proposals.count)
                for i in proposals.indices {
                    let c = proposals[i].grid
                    if i >= primaryCount || GridFinder.extendsOutside(c, in: raster) { proposals[i].needsEdges = true }
                    try Task.checkCancellation()
                    let full = try raster.cropped(c.crop)
                    let w = full.width
                    let h = full.height
                    var colour = 0
                    for y in 0..<c.rows {
                        for x in 0..<c.columns {
                            let rgb = full.rgb(x: (2 * x + 1) * w / (2 * c.columns), y: (2 * y + 1) * h / (2 * c.rows))
                            // A pink dot in the middle of a white square is a stitch symbol, so look near the edge too.
                            let edge = full.rgb(x: (4 * x + 1) * w / (4 * c.columns), y: (4 * y + 1) * h / (4 * c.rows))
                            if [rgb, edge].allSatisfy({ ($0.max() ?? 0) - ($0.min() ?? 0) > 32 }) { colour += 1 }
                        }
                    }
                    if colour * 16 >= c.rows * c.columns { proposals[i].colourwork = true }
                }
                scan.proposals += proposals
            }
        }
        try Task.checkCancellation()
        scan.title = PatternPlan.patternTitle(scan.pages.first, fallback: title)
        scan.suggestDirections()
        return scan
    }
}

@MainActor
enum PatternSource {
    /// Photo pages become a standard PDF so all existing backup, page preview
    /// and export paths work unchanged. No file is published until confirmation.
    static func photoPDF(_ images: [UIImage], destination: URL) throws {
        guard let first = images.first, images.count <= 100 else { throw PurlError.message("Choose 1–100 pages.") }
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: first.size))
        try renderer.writePDF(to: destination) { context in
            for image in images {
                let box = CGRect(origin: .zero, size: image.size)
                context.beginPage(withBounds: box, pageInfo: [:])
                image.draw(in: box)
            }
        }
    }
    static func image(_ data: Data) throws -> UIImage {
        guard let img = UIImage(data: try MediaFiles.normalizedJPEG(data)) else {
            throw PurlError.message("Choose a clear photo of your pattern.")
        }
        return img
    }
    static func page(_ url: URL, number: Int, pixels: CGFloat = 2000) throws -> UIImage {
        guard number > 0, let source = PDFDocument(url: url), number <= source.pageCount,
              let p = source.page(at: number - 1) else {
            throw PurlError.message("Page \(number) is unavailable.")
        }
        return UIImage(cgImage: try PDFScanner.render(p, pixels: pixels))
    }
}

@MainActor
extension AppStore {
    /// Draws the page again for charts saved before 2.6.1, whose frame pointed at the wrong place. Rows worked,
    /// repeats and legends are untouched. Charts whose PDF has gone keep their picture.
    func repairCharts(again: Bool = false) async {
        let done = "chartPagesRepaired"
        if again { UserDefaults.standard.removeObject(forKey: done) }
        guard !UserDefaults.standard.bool(forKey: done) else { return }
        struct Source: Hashable {
            var pdf: String
            var image: String
            var page: Int
        }
        func sources(_ data: AppData) -> [(pdf: String?, charts: [KnittingChart])] {
            data.projects.map { ($0.pattern?.filename, $0.charts ?? []) }
                + (data.patterns ?? []).map { ($0.isPDF ? $0.filename : nil, $0.charts ?? []) }
        }
        var work: [Source: [KnittingChart]] = [:]
        for (pdf, charts) in sources(data) {
            for chart in charts {
                if let pdf, let image = chart.imageFilename, let page = chart.sourcePage {
                    work[Source(pdf: pdf, image: image, page: page), default: []].append(chart)
                }
            }
        }
        for (source, charts) in work {
            guard AppData.safePatternName(source.pdf), AppData.safeMediaName(source.image) else { continue }
            let pdf = Self.patternsDirectory.appendingPathComponent(source.pdf)
            let picture = Self.mediaDirectory.appendingPathComponent(source.image)
            let drawn = await Task.detached(priority: .userInitiated) {
                PDFScanner.redraw(pdf, page: source.page, picture: picture, charts: charts)
            }.value
            guard let drawn else { continue }
            do {
                let name = try saveImage(drawn.jpeg)
                func fix(_ list: inout [KnittingChart]?) {
                    for i in list?.indices ?? 0..<0 {
                        guard let chart = list?[i], chart.imageFilename == source.image, chart.sourcePage == source.page,
                            let old = charts.first(where: { $0.id == chart.id && $0.crop == chart.crop }),
                            let crop = drawn.crops[old.id]
                        else { continue }
                        list?[i].imageFilename = name
                        list?[i].crop = crop
                    }
                }
                do {
                    try changeData { data in
                        for i in data.projects.indices where data.projects[i].pattern?.filename == source.pdf {
                            fix(&data.projects[i].charts)
                        }
                        for i in data.patterns?.indices ?? 0..<0 where data.patterns?[i].filename == source.pdf {
                            fix(&data.patterns![i].charts)
                        }
                    }
                } catch {
                    removeUnusedMedia([name])
                    throw error
                }
                removeUnusedMedia([source.image, name])
            } catch {
                // Try again the next time the app opens.
                return
            }
        }
        UserDefaults.standard.set(true, forKey: done)
    }
}

extension PDFScanner {
    /// Nil when the saved picture is already right, or belongs to another page.
    static func redraw(_ pdf: URL, page number: Int, picture: URL, charts: [KnittingChart]) -> (jpeg: Data, crops: [UUID: ChartCrop])? {
        guard number > 0, let document = PDFDocument(url: pdf), number <= document.pageCount,
            let page = document.page(at: number - 1), let ref = page.pageRef,
            let source = CGImageSourceCreateWithURL(picture as CFURL, nil),
            let saved = CGImageSourceCreateImageAtIndex(source, 0, nil), let old = try? raster(saved)
        else { return nil }
        let box = ref.getBoxRect(.mediaBox)
        let turned = abs(Int(ref.rotationAngle)) % 180 != 0
        let size = ChartPlacement.Size(
            width: turned ? box.height : box.width, height: turned ? box.width : box.height)
        guard ChartPlacement.isShrunk(old, page: size), let image = try? render(page, pixels: 2800),
            let new = try? raster(image), ChartPlacement.samePage(old, new, page: size),
            let jpeg = UIImage(cgImage: image).jpegData(compressionQuality: 0.98)
        else { return nil }
        let grids = GridFinder.find(new)
        let canvas = ChartPlacement.Size(width: Double(old.width), height: Double(old.height))
        var crops: [UUID: ChartCrop] = [:]
        for chart in charts {
            crops[chart.id] = ChartPlacement.repaired(chart, saved: canvas, page: size, grids: grids)
        }
        return (jpeg, crops)
    }
}
