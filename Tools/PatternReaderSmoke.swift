import Foundation
import CoreGraphics
import CoreText
import PDFKit

/// Keep this test self-contained. Draw a disposable raster page with no selectable text.
@main
struct PatternReaderSmoke {
    static func main() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        var bounds = CGRect(x: 0, y: 0, width: 1400, height: 2000)
        guard let context = CGContext(data: nil, width: 1400, height: 2000, bitsPerComponent: 8,
                                      bytesPerRow: 5600, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let pdf = CGContext(url as CFURL, mediaBox: &bounds, nil) else {
            throw PurlError.message("Could not create the test page.")
        }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(bounds)
        let font = CTFontCreateWithName("Helvetica" as CFString, 54, nil)
        let attributes: [NSAttributedString.Key: Any] = [NSAttributedString.Key(kCTFontAttributeName as String): font]
        for (index, row) in ["BODY", "Cast on 48 stitches.", "Row 1: Knit.", "Row 2: Purl."].enumerated() {
            let text = NSAttributedString(string: row, attributes: attributes)
            context.textPosition = CGPoint(x: 98, y: CGFloat(1740 - 114 * index))
            CTLineDraw(CTLineCreateWithAttributedString(text), context)
        }
        guard let image = context.makeImage() else { throw PurlError.message("Could not rasterise the test pattern.") }
        pdf.beginPDFPage(nil)
        pdf.draw(image, in: bounds)
        pdf.endPDFPage()
        pdf.closePDF()
        let scan = try PDFScanner.scan(url: url, title: "Raster test", forceOCR: false) { _, _ in }
        let draft = PatternPlan.make(pages: scan.pages, charts: [])
        print("Synthetic OCR", scan.pages.map(\.text), scan.warnings)
        guard scan.pages.count == 1, scan.pages.first?.usedOCR == true,
              draft.steps.compactMap({ $0.castOn?.target }) == [48],
              draft.steps.contains(where: { PatternPlan.rowText($0.instruction, row: 2)?.lowercased().contains("purl") == true })
        else { throw PurlError.message("The scanned cast-on or second row did not match.") }
        print("Apple Vision and PDFKit passed the synthetic image-only import.")
    }
}
