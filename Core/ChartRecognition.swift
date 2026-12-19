import Foundation

/// Portable image analysis. Inputs are upright sRGB pixels, row-major RGBA.
struct ChartRaster: Sendable {
    var width: Int
    var height: Int
    var rgba: [UInt8]
    var valid: Bool { width > 0 && height > 0 && width <= 4000 && height <= 4000 && rgba.count == width * height * 4 }
    func cropped(_ crop: ChartCrop) throws -> ChartRaster {
        guard valid, [crop.left, crop.top, crop.width, crop.height].allSatisfy({ $0.isFinite }), crop.left >= 0,
            crop.top >= 0, crop.width > 0, crop.height > 0, crop.left + crop.width <= 1.001,
            crop.top + crop.height <= 1.001
        else { throw PurlError.message("Invalid chart image or crop.") }
        let left = min(width - 1, Int(crop.left * Double(width)))
        let top = min(height - 1, Int(crop.top * Double(height)))
        let w = min(width - left, max(1, Int(crop.width * Double(width))))
        let h = min(height - top, max(1, Int(crop.height * Double(height))))
        var pixels: [UInt8] = []
        pixels.reserveCapacity(w * h * 4)
        for y in top..<(top + h) {
            pixels.append(contentsOf: rgba[((y * width + left) * 4)..<((y * width + left + w) * 4)])
        }
        return ChartRaster(width: w, height: h, rgba: pixels)
    }
    func rgb(x: Int, y: Int) -> [Double] {
        let i = (min(height - 1, max(0, y)) * width + min(width - 1, max(0, x))) * 4
        return [Double(rgba[i]), Double(rgba[i + 1]), Double(rgba[i + 2])]
    }
    func dark(x: Int, y: Int) -> Bool {
        let i = (y * width + x) * 4
        return (Int(rgba[i]) * 3 + Int(rgba[i + 1]) * 6 + Int(rgba[i + 2])) < 1250
    }
}

struct DetectedGrid: Equatable {
    var rows: Int
    var columns: Int
    var crop: ChartCrop
}

enum ChartScanMode: String, CaseIterable, Sendable {
    case symbols = "Lace / symbols"
    case colours = "Colourwork"
}

struct DetectedSymbolGroup: Identifiable {
    var id: String { symbol.id }
    var symbol: ChartSymbol
    var sampleRow: Int
    var sampleColumn: Int
    var count: Int
}

struct ChartScanResult {
    var cells: [String]
    var groups: [DetectedSymbolGroup]
    var unknownCells: Int
}

enum ChartRecognition {
    /// Projection peaks must form a regular lattice on both axes. Text, cable
    /// charts with merged cells and angled photos can fail; never guess sizes.
    static func grid(in image: ChartRaster) -> DetectedGrid? {
        guard image.valid else { return nil }
        var xs = Array(repeating: 0.0, count: image.width)
        var ys = Array(repeating: 0.0, count: image.height)
        for y in 0..<image.height {
            for x in 0..<image.width where image.dark(x: x, y: y) {
                xs[x] += 1
                ys[y] += 1
            }
        }
        guard let horizontal = regularLines(ys.map { $0 / Double(image.width) }),
            let vertical = regularLines(xs.map { $0 / Double(image.height) })
        else { return nil }
        return DetectedGrid(
            rows: horizontal.count - 1, columns: vertical.count - 1,
            crop: ChartCrop(
                left: Double(vertical.first!) / Double(image.width),
                top: Double(horizontal.first!) / Double(image.height),
                width: Double(vertical.last! - vertical.first!) / Double(image.width),
                height: Double(horizontal.last! - horizontal.first!) / Double(image.height)))
    }
    private static func regularLines(_ values: [Double]) -> [Int]? {
        guard let peak = values.max(), peak >= 0.3 else { return nil }
        let threshold = max(0.3, peak * 0.65)
        var peaks: [Int] = []
        var start: Int?
        for i in 0...values.count {
            let above = i < values.count && values[i] >= threshold
            if above && start == nil { start = i }
            if !above, let first = start {
                peaks.append((first + i - 1) / 2)
                start = nil
            }
        }
        guard peaks.count >= 3, peaks.count <= 500 else { return nil }
        var best: [Int] = []
        for i in 0..<(peaks.count - 2) {
            let spacing = peaks[i + 1] - peaks[i]
            guard spacing >= 6 else { continue }
            var sequence = [peaks[i], peaks[i + 1]]
            for next in peaks.dropFirst(i + 2) {
                let gap = next - sequence.last!
                if abs(gap - spacing) <= max(2, spacing / 12) { sequence.append(next) } else { break }
            }
            if sequence.count > best.count { best = sequence }
        }
        guard (3...101).contains(best.count) else { return nil }
        return best
    }

    static func scan(_ image: ChartRaster, rows: Int, columns: Int, mode: ChartScanMode, tolerance: Double = 0.08)
        throws -> ChartScanResult
    {
        guard image.valid, (1...100).contains(rows), (1...100).contains(columns), image.width / columns >= 8,
            image.height / rows >= 8
        else {
            throw PurlError.message(
                "Use a clearer image with at least 8 pixels per chart cell, and check the row/column counts.")
        }
        let limit = max(0.01, min(0.3, tolerance))
        var result = ChartScanResult(cells: Array(repeating: "", count: rows * columns), groups: [], unknownCells: 0)
        var fingerprints: [[Double]] = []
        for row in 1...rows {
            for col in 0..<columns {
                if Task.isCancelled { throw CancellationError() }
                let descriptor = fingerprint(image, row: row, column: col, rows: rows, columns: columns, mode: mode)
                let distances = fingerprints.enumerated().map {
                    ($0.offset, distance($0.element, descriptor, mode: mode))
                }.sorted { $0.1 < $1.1 }
                var group: Int?
                if let best = distances.first, best.1 <= limit {
                    // An ambiguous match remains unknown rather than silently choosing.
                    if distances.count < 2 || distances[1].1 - best.1 > limit * 0.20 { group = best.0 }
                } else if fingerprints.count < 64 {
                    group = fingerprints.count
                    fingerprints.append(descriptor)
                    let colour =
                        mode == .colours
                        ? String(
                            format: "%02X%02X%02X", Int(descriptor[0] * 255), Int(descriptor[1] * 255),
                            Int(descriptor[2] * 255)) : "FFF7FA"
                    let symbol = ChartSymbol(mark: String(fingerprints.count), instruction: "", colour: colour)
                    result.groups.append(
                        DetectedSymbolGroup(symbol: symbol, sampleRow: row, sampleColumn: col, count: 0))
                }
                if let group {
                    result.cells[(row - 1) * columns + col] = result.groups[group].id
                    result.groups[group].count += 1
                } else {
                    result.unknownCells += 1
                }
            }
        }
        return result
    }

    private static func fingerprint(
        _ image: ChartRaster, row: Int, column: Int, rows: Int, columns: Int, mode: ChartScanMode
    ) -> [Double] {
        let w = Double(image.width) / Double(columns)
        let h = Double(image.height) / Double(rows)
        let left = Double(column) * w
        let top = Double(rows - row) * h
        var red: [Double] = []
        var green: [Double] = []
        var blue: [Double] = []
        var mask: [Double] = []
        // Ignore grid borders. Scale the interior to a common 16 × 16 sample.
        for y in 0..<16 {
            for x in 0..<16 {
                let rgb = image.rgb(
                    x: Int(left + w * (0.16 + 0.68 * (Double(x) + 0.5) / 16)),
                    y: Int(top + h * (0.16 + 0.68 * (Double(y) + 0.5) / 16)))
                red.append(rgb[0])
                green.append(rgb[1])
                blue.append(rgb[2])
                mask.append((rgb[0] * 0.3 + rgb[1] * 0.6 + rgb[2] * 0.1) < 175 ? 1 : 0)
            }
        }
        if mode == .colours { return [red.sorted()[192] / 255, green.sorted()[192] / 255, blue.sorted()[192] / 255] }
        return mask
    }
    private static func distance(_ a: [Double], _ b: [Double], mode: ChartScanMode) -> Double {
        if mode == .colours { return sqrt(zip(a, b).reduce(0) { $0 + pow($1.0 - $1.1, 2) } / 3) }
        let countA = a.reduce(0, +)
        let countB = b.reduce(0, +)
        if countA == 0 || countB == 0 { return countA == countB ? 0 : 1 }
        // Symmetric one-pixel neighbourhood matching tolerates sampling phase
        // and thin antialiased strokes, while opposing diagonals remain distinct.
        let densityDifference = abs(countA - countB) / max(countA, countB)
        if densityDifference > 0.5 { return densityDifference }
        var unmatched = 0.0
        var different = 0.0
        for i in 0..<256 {
            different += abs(a[i] - b[i])
            if a[i] == b[i] { continue }
            let x = i % 16
            let y = i / 16
            let other = a[i] > 0 ? b : a
            var found = false
            for yy in max(0, y - 1)...min(15, y + 1) {
                for xx in max(0, x - 1)...min(15, x + 1) where other[yy * 16 + xx] > 0 { found = true }
            }
            if !found { unmatched += 1 }
        }
        return unmatched / (countA + countB) + 0.1 * different / max(countA, countB)
    }
}
