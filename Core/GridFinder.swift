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
                    var y0 = run[0]
                    var y1 = run.last!
                    let height = y1 - y0
                    let pad = max(5, (x1 - x0) / 60)
                    var columns: [Int] = []
                    func ruled(_ x: Int, _ rows: ClosedRange<Int>) -> Bool {
                        var dark = 0
                        for y in rows {
                            let v = Int(lum[y * w + x])
                            let side = Int(max(lum[y * w + max(0, x - 3)], lum[y * w + min(w - 1, x + 3)]))
                            if threshold == 0 ? (v < 110 || v + 17 < side) : (v < threshold) { dark += 1 }
                        }
                        return dark * 100 >= rows.count * 76
                    }
                    for x in max(0, x0 - pad)...min(w - 1, x1 + pad) where ruled(x, y0...y1) { columns.append(x) }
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
                        // Rows drawn a little unevenly can end the run one short. Take in the next line on either
                        // side when it is a row away and the columns carry on to it.
                        var rows = run.count - 1
                        func joins(_ range: ClosedRange<Int>) -> Bool {
                            let reached = vertical.filter { x in
                                (max(0, x - 1)...min(w - 1, x + 1)).contains { ruled($0, range) }
                            }
                            return reached.count * 10 >= vertical.count * 9
                        }
                        let slack = max(2, dy * 0.14)
                        while rows < 100, let y = horizontal.last(where: { $0 < y0 && abs(Double(y0 - $0) - dy) <= slack }),
                            joins(y...y0)
                        {
                            y0 = y
                            rows += 1
                        }
                        while rows < 100, let y = horizontal.first(where: { $0 > y1 && abs(Double($0 - y1) - dy) <= slack }),
                            joins(y1...y)
                        {
                            y1 = y
                            rows += 1
                        }
                        if (0.35...2.8).contains(dx / dy) {
                            let box = ChartCrop(
                                left: Double(l) / Double(w), top: Double(y0) / Double(h),
                                width: Double(r - l) / Double(w), height: Double(y1 - y0) / Double(h))
                            let grid = DetectedGrid(rows: rows, columns: vertical.count - 1, crop: box)
                            if isDrawn(grid, lum: lum, width: w, height: h) { found.append(grid) }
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

    /// Knitted fabric, paving and windows in a photo can line up like a few rows of a chart. A real chart has squares of
    /// one flat colour, or at least rules of one even ink. Photos have neither. A larger grid never lines up by chance.
    private static func isDrawn(_ grid: DetectedGrid, lum: [UInt8], width w: Int, height h: Int) -> Bool {
        let left = grid.crop.left * Double(w)
        let top = grid.crop.top * Double(h)
        let dx = grid.crop.width * Double(w) / Double(grid.columns)
        let dy = grid.crop.height * Double(h) / Double(grid.rows)
        // Squares this small could not be read on the page.
        guard min(dx, dy) >= 6 else { return false }
        if grid.rows >= 4 && grid.columns >= 4 && grid.rows * grid.columns >= 60 { return true }
        func light(_ x: Double, _ y: Double) -> Int {
            Int(lum[min(h - 1, max(0, Int(y.rounded()))) * w + min(w - 1, max(0, Int(x.rounded())))])
        }
        // The share of each square that is close to one shade.
        var flat = 0.0
        for row in 0..<grid.rows {
            for column in 0..<grid.columns {
                var shades: [Int] = []
                for i in 0..<36 {
                    let x = left + (Double(column) + 0.25 + 0.1 * Double(i % 6)) * dx
                    shades.append(light(x, top + (Double(row) + 0.25 + 0.1 * Double(i / 6)) * dy))
                }
                shades.sort()
                var first = 0
                var most = 0
                for last in shades.indices {
                    while shades[last] - shades[first] > 16 { first += 1 }
                    most = max(most, last - first + 1)
                }
                flat += Double(most) / 36
            }
        }
        if flat >= 0.6 * Double(grid.rows * grid.columns) { return true }
        // How much the ink varies along each rule.
        func variation(_ count: Int, _ shade: (Int) -> Int) -> Int {
            let shades = (0..<count).map(shade).sorted()
            return shades[count * 9 / 10] - shades[count / 10]
        }
        var rules: [Int] = []
        for row in 0...grid.rows {
            rules.append(variation(grid.columns * 6) { i in
                let x = left + (Double(i) + 0.5) * dx / 6
                return (-2...2).map { light(x, top + Double(row) * dy + Double($0)) }.min() ?? 0
            })
        }
        for column in 0...grid.columns {
            rules.append(variation(grid.rows * 6) { i in
                let y = top + (Double(i) + 0.5) * dy / 6
                return (-2...2).map { light(left + Double(column) * dx + Double($0), y) }.min() ?? 0
            })
        }
        return rules.sorted()[rules.count / 2] <= 20
    }

    /// Check all four sides. Several rules still running outside a proposed edge
    /// usually mean the crop missed one or more rows or columns.
    static func extendsOutside(_ grid: DetectedGrid, in image: ChartRaster) -> Bool {
        let b = grid.crop
        guard image.valid, (1...100).contains(grid.rows), (1...100).contains(grid.columns),
              b.left >= 0, b.top >= 0, b.width > 0, b.height > 0,
              b.left + b.width <= 1.001, b.top + b.height <= 1.001 else { return false }
        let left = b.left * Double(image.width), top = b.top * Double(image.height)
        let width = b.width * Double(image.width), height = b.height * Double(image.height)
        func continues(from start: Double, length: Double, count: Int,
                       across origin: Double, span: Double, divisions: Int, horizontal: Bool) -> Bool {
            let inset = max(4, min(12, Int(length / Double(count) / 3)))
            for edge in [Int(start.rounded()) - inset, Int((start + length).rounded()) + inset] {
                var matches = 0
                for i in 0...divisions {
                    let rule = Int((origin + span * Double(i) / Double(divisions)).rounded())
                    if (-2...2).contains(where: { offset in
                        let x = horizontal ? edge : rule + offset
                        let y = horizontal ? rule + offset : edge
                        return x >= 0 && x < image.width && y >= 0 && y < image.height && image.dark(x: x, y: y)
                    }) { matches += 1 }
                }
                if matches * 10 >= (divisions + 1) * 7 { return true }
            }
            return false
        }
        return continues(from: top, length: height, count: grid.rows,
                         across: left, span: width, divisions: grid.columns, horizontal: false)
            || continues(from: left, length: width, count: grid.columns,
                         across: top, span: height, divisions: grid.rows, horizontal: true)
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

/// Versions before 2.6.1 drew small PDF pages at their own size in the middle of a larger picture. The chart was
/// found in a 2000-pixel picture but saved with a 2800-pixel one, so its frame pointed at the wrong place.
enum ChartPlacement {
    struct Size: Equatable {
        var width: Double
        var height: Double
        var long: Double { max(width, height) }
    }

    /// Everything on the page sits inside the middle, with wide empty margins on all four sides.
    static func isShrunk(_ image: ChartRaster, page: Size? = nil) -> Bool {
        guard image.valid else { return false }
        let w = Double(image.width)
        let h = Double(image.height)
        var x = 0.22 * w
        var y = 0.22 * h
        if let page {
            guard page.width > 0, page.height > 0, page.long * 1.2 < max(w, h) else { return false }
            x = (w - page.width) / 2 - 4
            y = (h - page.height) / 2 - 4
        }
        var inked = false
        for row in 0..<image.height {
            let middle = Double(row) >= y && Double(row) < h - y
            for column in 0..<image.width where image.ink(x: column, y: row) {
                guard middle, Double(column) >= x, Double(column) < w - x else { return false }
                inked = true
            }
        }
        return inked
    }

    /// Where a frame drawn on the shrunken picture belongs on the page itself.
    static func onPage(_ crop: ChartCrop, canvas: Size, page: Size) -> ChartCrop {
        func side(_ start: Double, _ length: Double, _ canvas: Double, _ page: Double) -> (Double, Double) {
            let first = min(0.99, max(0, (start * canvas - (canvas - page) / 2) / page))
            let last = min(1, max(first + 0.01, ((start + length) * canvas - (canvas - page) / 2) / page))
            return (first, last - first)
        }
        let x = side(crop.left, crop.width, canvas.width, page.width)
        let y = side(crop.top, crop.height, canvas.height, page.height)
        return ChartCrop(left: x.0, top: y.0, width: x.1, height: y.1)
    }

    /// The frame for a freshly drawn page. `saved` was drawn on the old picture, or on the smaller one used to find it.
    static func repaired(_ chart: KnittingChart, saved: Size, page: Size, grids: [DetectedGrid]) -> ChartCrop {
        let scale = 2000 / page.long
        let scan = Size(width: (page.width * scale).rounded(), height: (page.height * scale).rounded())
        let choices = (chart.alignedOnDesk == true ? [saved, scan] : [scan, saved])
            .map { onPage(chart.crop, canvas: $0, page: page) }
        let same = grids.filter { $0.rows == chart.rows && $0.columns == chart.columns }
        for choice in choices {
            if let grid = best(same, for: choice) { return chart.alignedOnDesk == true ? choice : grid.crop }
        }
        return choices[0]
    }

    /// The frame to show for a saved picture. Nil when there is nothing at all inside the saved frame.
    static func locate(_ chart: KnittingChart, in image: ChartRaster) -> ChartCrop? {
        guard let area = try? image.cropped(chart.crop) else { return nil }
        let shrunk = isShrunk(image)
        if !shrunk && area.spread(where: area.dark) >= 7 { return chart.crop }
        let grids = GridFinder.find(image)
        if best(grids, for: chart.crop) != nil { return chart.crop }
        let same = grids.filter { $0.rows == chart.rows && $0.columns == chart.columns }
        if shrunk {
            let ratio = 2000.0 / 2800
            let c = chart.crop
            let moved = ChartCrop(
                left: c.left * ratio + (1 - ratio) / 2, top: c.top * ratio + (1 - ratio) / 2, width: c.width * ratio,
                height: c.height * ratio)
            if let grid = best(same, for: moved) { return grid.crop }
        }
        if same.count == 1 { return same[0].crop }
        return area.spread(where: area.ink) > 0 ? chart.crop : nil
    }

    /// The old picture and the new one show the same page, so another pattern's page is never swapped in.
    static func samePage(_ old: ChartRaster, _ new: ChartRaster, page: Size) -> Bool {
        guard old.valid, new.valid, page.width > 0, page.height > 0 else { return false }
        let x = (Double(old.width) - page.width) / 2
        let y = (Double(old.height) - page.height) / 2
        guard x >= 0, y >= 0 else { return false }
        let columns = 40
        let rows = 56
        func cells(_ image: ChartRaster, _ left: Double, _ top: Double, _ width: Double, _ height: Double) -> Set<Int> {
            var result = Set<Int>()
            for row in max(0, Int(top))..<min(image.height, Int(top + height)) {
                for column in max(0, Int(left))..<min(image.width, Int(left + width)) where image.ink(x: column, y: row) {
                    let a = min(rows - 1, Int((Double(row) - top) / height * Double(rows)))
                    let b = min(columns - 1, max(0, Int((Double(column) - left) / width * Double(columns))))
                    result.insert(max(0, a) * columns + b)
                }
            }
            return result
        }
        let a = cells(old, x, y, page.width, page.height)
        let b = cells(new, 0, 0, Double(new.width), Double(new.height))
        return !a.isEmpty && Double(a.intersection(b).count) >= 0.7 * Double(a.union(b).count)
    }

    private static func best(_ grids: [DetectedGrid], for crop: ChartCrop) -> DetectedGrid? {
        func match(_ g: ChartCrop) -> Double {
            let w = max(0, min(crop.left + crop.width, g.left + g.width) - max(crop.left, g.left))
            let h = max(0, min(crop.top + crop.height, g.top + g.height) - max(crop.top, g.top))
            return w * h / (crop.width * crop.height + g.width * g.height - w * h)
        }
        return grids.filter { match($0.crop) > 0.8 }.max { match($0.crop) < match($1.crop) }
    }
}

extension ChartRaster {
    /// Any mark on the paper, including pale grey ruling.
    func ink(x: Int, y: Int) -> Bool {
        let i = (y * width + x) * 4
        return Int(rgba[i]) * 3 + Int(rgba[i + 1]) * 6 + Int(rgba[i + 2]) < 2250
    }

    /// How many of 16 equal tiles hold a matching pixel.
    func spread(where matches: (Int, Int) -> Bool) -> Int {
        var tiles = Set<Int>()
        for y in 0..<height {
            for x in 0..<width where matches(x, y) {
                tiles.insert(4 * (y * 4 / height) + x * 4 / width)
                if tiles.count == 16 { return 16 }
            }
        }
        return tiles.count
    }
}
