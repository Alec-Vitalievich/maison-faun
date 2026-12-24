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
            "yoke",
        ]
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        return (request.results ?? []).compactMap { result -> LocatedText? in
            guard let text = result.topCandidates(1).first?.string else { return nil }
            let b = result.boundingBox
            return LocatedText(
                text: text, bounds: ChartCrop(left: b.minX, top: 1 - b.maxY, width: b.width, height: b.height))
        }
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
                let grids = GridFinder.find(raster)
                try Task.checkCancellation()
                let extracted = page.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let ocr = forceOCR || extracted.count < 30
                var lines = [LocatedText]()
                if ocr || !grids.isEmpty {
                    do { lines = try recognise(image) } catch {
                        scan.warnings.append("Text recognition failed on page \(index+1). Check the original.")
                    }
                }
                let text = ocr && !lines.isEmpty ? lines.map(\.text).joined(separator: "\n") : extracted
                let source = PatternPage(number: index + 1, text: text, usedOCR: ocr && !lines.isEmpty)
                scan.pages.append(source)
                var proposals = PatternPlan.proposals(
                    grids: grids, page: source, lines: lines, offset: scan.proposals.count)
                for i in proposals.indices {
                    let c = proposals[i].grid
                    if GridFinder.extendsOutside(c, in: raster) { proposals[i].needsEdges = true }
                    let full = try raster.cropped(c.crop)
                    let w = full.width
                    let h = full.height
                    var colour = 0
                    for y in 0..<c.rows {
                        for x in 0..<c.columns {
                            let rgb = full.rgb(x: (2 * x + 1) * w / (2 * c.columns), y: (2 * y + 1) * h / (2 * c.rows))
                            if (rgb.max() ?? 0) - (rgb.min() ?? 0) > 32 { colour += 1 }
                        }
                    }
                    if colour * 16 >= c.rows * c.columns { proposals[i].colourwork = true }
                }
                scan.proposals += proposals
            }
        }
        try Task.checkCancellation()
        scan.title = PatternPlan.patternTitle(scan.pages.first, fallback: title)
        let allText = scan.pages.map(\.text).joined(separator: "\n")
        if allText.range(of: #"(?i)\b(in the round|round\s+1|rnd\s+1)\b"#, options: .regularExpression) != nil {
            for i in scan.proposals.indices { scan.proposals[i].direction = .round }
        }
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
        guard let source = PDFDocument(url: url), let p = source.page(at: number - 1) else {
            throw PurlError.message("Page \(number) is unavailable.")
        }
        return UIImage(cgImage: try PDFScanner.render(p, pixels: pixels))
    }
}
