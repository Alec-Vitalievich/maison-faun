import Foundation

/// Finds several independent, regular grids on a page. Coordinates are
/// normalised against the upright page, not the displayed thumbnail.
enum GridFinder {
    private struct Stroke {
        var y: Int, left: Int, right: Int
        var width: Int { right - left }
        func linesUp(with other: Stroke) -> Bool {
            let margin = max(7, width / 40)
            return abs(left - other.left) <= margin && abs(right - other.right) <= margin
        }
    }

    static func find(_ image: ChartRaster) -> [DetectedGrid] {
        guard image.valid, image.width >= 30, image.height >= 18 else { return [] }
        let w = image.width
        let h = image.height
        var lum = [UInt8](repeating: 0, count: w * h)
        for k in lum.indices {
            let i = k * 4
            lum[k] = UInt8((Int(image.rgba[i]) * 3 + Int(image.rgba[i + 1]) * 6 + Int(image.rgba[i + 2])) / 10)
        }
        var found: [DetectedGrid] = []
        // Two fixed cuts handle colour fills and fine grey ruling. The third
        // picks up pale lines on unevenly lit paper, using local contrast.
        for threshold in [144, 204, 0] {
            var families: [[Stroke]] = []
            for y in 0..<h {
                if y % 64 == 0 && Task.isCancelled { return [] }
                let up = max(0, y - 3) * w
                let down = min(h - 1, y + 3) * w
                let base = y * w
                var start = -1
                var last = -1
                for x in 0...w {
                    if x < w {
                        let v = Int(lum[base + x])
                        let active =
                            threshold > 0 ? v < threshold : (v < 110 || v + 17 < Int(max(lum[up + x], lum[down + x])))
                        if active {
                            if start < 0 { start = x }
                            last = x
                            continue
                        }
                    }
                    if start >= 0 && (x == w || x - last > 2) {
                        if last - start >= max(28, w / 30) {
                            let line = Stroke(y: y, left: start, right: last)
                            if let i = families.lastIndex(where: { $0[0].linesUp(with: line) }) {
                                families[i].append(line)
                            } else if families.count < 600 {
                                families.append([line])
                            }
                        }
                        start = -1
                    }
                }
            }
            for family in families where family.count >= 3 {
                let x0 = family.map(\.left).sorted()[family.count / 2]
                let x1 = family.map(\.right).sorted()[family.count / 2]
                let horizontal = centres(family.map(\.y))
                var cursor = 0
                while cursor + 2 < horizontal.count {
                    let run = lattice(horizontal, start: cursor)
                    guard run.count >= 3 else {
                        cursor += 1
                        continue
                    }
                    let y0 = run[0]
                    let y1 = run.last!
                    let height = y1 - y0
                    let pad = max(5, (x1 - x0) / 60)
                    var columns: [Int] = []
                    for x in max(0, x0 - pad)...min(w - 1, x1 + pad) {
                        var dark = 0
                        for y in y0...y1 {
                            let v = Int(lum[y * w + x])
                            let side = Int(max(lum[y * w + max(0, x - 3)], lum[y * w + min(w - 1, x + 3)]))
                            if threshold == 0 ? (v < 110 || v + 17 < side) : (v < threshold) { dark += 1 }
                        }
                        if dark * 100 >= (height + 1) * 76 { columns.append(x) }
                    }
                    let vs = centres(columns)
                    var vertical: [Int] = []
                    for start in vs.indices where vs[start] <= x0 + pad {
                        let trial = lattice(vs, start: start)
                        if trial.count > vertical.count { vertical = trial }
                    }
                    let prior = found.count
                    if let l = vertical.first, let r = vertical.last, abs(x1 - r) <= pad,
                        (3...101).contains(vertical.count), run.count <= 101
                    {
                        let dx = Double(r - l) / Double(vertical.count - 1)
                        let dy = Double(height) / Double(run.count - 1)
                        if (0.35...2.8).contains(dx / dy) {
                            let box = ChartCrop(
                                left: Double(l) / Double(w), top: Double(y0) / Double(h),
                                width: Double(r - l) / Double(w), height: Double(height) / Double(h))
                            found.append(DetectedGrid(rows: run.count - 1, columns: vertical.count - 1, crop: box))
                        }
                    }
                    // An accidental pitch can bridge the gap between two
                    // same-width charts. Do not consume an unverified run.
                    cursor += found.count == prior ? 1 : max(1, run.count - 1)
                }
            }
        }
        var unique: [DetectedGrid] = []
        for candidate in found.sorted(by: { $0.rows * $0.columns > $1.rows * $1.columns }) {
            if !unique.contains(where: { overlaps($0.crop, candidate.crop) }) { unique.append(candidate) }
        }
        return unique.sorted { a, b in
            a.crop.top == b.crop.top ? a.crop.left < b.crop.left : a.crop.top < b.crop.top
        }
    }

    /// A cropped screenshot can end mid-chart. Look beyond the extreme
    /// rules for vertical strokes continuing into the surrounding margin.
    static func extendsOutside(_ grid: DetectedGrid, in image: ChartRaster) -> Bool {
        guard image.valid else { return false }
        let b = grid.crop
        let top = Int((b.top * Double(image.height)).rounded())
        let bottom = Int(((b.top + b.height) * Double(image.height)).rounded())
        let dy = max(4, min(12, (bottom - top) / grid.rows / 3))
        for edge in [top - dy, bottom + dy] where edge >= 0 && edge < image.height {
            var matches = 0
            for i in 0...grid.columns {
                let x = Int(((b.left + b.width * Double(i) / Double(grid.columns)) * Double(image.width)).rounded())
                if (-2...2).contains(where: { off in
                    let k = x + off
                    return k >= 0 && k < image.width && image.dark(x: k, y: edge)
                }) {
                    matches += 1
                }
            }
            if matches * 10 >= (grid.columns + 1) * 7 { return true }
        }
        return false
    }

    private static func centres(_ indexes: [Int]) -> [Int] {
        guard var first = indexes.first else { return [] }
        var last = first
        var result: [Int] = []
        for n in indexes.dropFirst() {
            if n - last > 1 {
                if last - first <= 9 { result.append((first + last) / 2) }
                first = n
            }
            last = n
        }
        if last - first <= 9 { result.append((first + last) / 2) }
        return result
    }

    private static func lattice(_ lines: [Int], start: Int) -> [Int] {
        guard start + 2 < lines.count else { return [] }
        let pitch = lines[start + 1] - lines[start]
        guard pitch >= 5 else { return [] }
        var seq = [lines[start], lines[start + 1]]
        for y in lines.dropFirst(start + 2) {
            let mean = Double(seq.last! - seq[0]) / Double(seq.count - 1)
            let error = Double(y - seq.last!) - mean
            if abs(error) <= max(2, mean * 0.09) { seq.append(y) } else if error > 0 { break }
        }
        return seq
    }

    private static func overlaps(_ a: ChartCrop, _ b: ChartCrop) -> Bool {
        let w = max(0, min(a.left + a.width, b.left + b.width) - max(a.left, b.left))
        let h = max(0, min(a.top + a.height, b.top + b.height) - max(a.top, b.top))
        return w * h > 0.6 * min(a.width * a.height, b.width * b.height)
    }
}
