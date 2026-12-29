import Foundation

struct ChartSymbol: Identifiable, Codable, Equatable {
    var id = UUID().uuidString
    var mark: String
    var instruction: String
    var wrongSideInstruction: String = ""
    var colour: String
    var noStitch = false

    /// Black marks can't be read on dark yarn colours, so those get white ones.
    var lightMark: Bool {
        guard let value = UInt64(colour.replacingOccurrences(of: "#", with: ""), radix: 16) else { return false }
        func linear(_ shift: UInt64) -> Double {
            let part = Double((value >> shift) & 255) / 255
            return part <= 0.04045 ? part / 12.92 : pow((part + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(16) + 0.7152 * linear(8) + 0.0722 * linear(0) < 0.18
    }

    static var starterLegend: [ChartSymbol] {
        [
            ChartSymbol(id: "knit", mark: "K", instruction: "Knit 1", wrongSideInstruction: "Purl 1", colour: "FFF7FA"),
            ChartSymbol(id: "purl", mark: "P", instruction: "Purl 1", wrongSideInstruction: "Knit 1", colour: "F9DBE7"),
            ChartSymbol(
                id: "yo", mark: "○", instruction: "Yarn over", wrongSideInstruction: "Yarn over", colour: "FFF5CA"),
            ChartSymbol(
                id: "k2tog", mark: "/", instruction: "Knit 2 together", wrongSideInstruction: "", colour: "DDF1EC"),
            ChartSymbol(
                id: "ssk", mark: "\\", instruction: "Slip, slip, knit", wrongSideInstruction: "", colour: "DDEAF6"),
            ChartSymbol(
                id: "A", mark: "A", instruction: "Knit 1 with colour A", wrongSideInstruction: "Purl 1 with colour A",
                colour: "FFBDD6"),
            ChartSymbol(
                id: "B", mark: "B", instruction: "Knit 1 with colour B", wrongSideInstruction: "Purl 1 with colour B",
                colour: "B9DAD5"),
            ChartSymbol(
                id: "none", mark: "–", instruction: "No stitch", wrongSideInstruction: "No stitch", colour: "D4D4D4",
                noStitch: true),
        ]
    }
}

enum ChartDirection: String, Codable, CaseIterable {
    case round = "Every row right to left"
    case flatRight = "Flat: row 1 right to left"
    case flatLeft = "Flat: row 1 left to right"
}

struct ChartCrop: Codable, Equatable {
    var left = 0.0
    var top = 0.0
    var width = 1.0
    var height = 1.0
}

struct KnittingChart: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var rows: Int
    var columns: Int
    // Physical positions: bottom row first; each stored row goes left to right.
    // Empty IDs mean untranscribed cells. Never guess symbols from a picture.
    var cells: [String]
    var legend = ChartSymbol.starterLegend
    var imageFilename: String? = nil
    var alignedOnDesk: Bool? = nil
    var crop = ChartCrop()
    var direction = ChartDirection.flatRight
    var rowOneIsRightSide = true
    var repeats = true
    var repeatNumber = 1
    var currentRow = 1
    var currentStitch = 0
    var finished = false
    var countsTowardStatistics: Bool? = nil
    var detectionReviewed: Bool? = nil
    var sourcePage: Int? = nil
    var colourwork: Bool? = nil
    /// Your own number of repeats. Zero never stops. Nil follows the guide.
    var repeatGoal: Int? = nil

    init(name: String, rows: Int = 20, columns: Int = 20) {
        self.name = name
        self.rows = rows
        self.columns = columns
        cells = Array(repeating: "", count: max(0, rows * columns))
    }

    var rightToLeft: Bool {
        let absoluteRow = (repeatNumber - 1) * rows + currentRow
        switch direction {
        case .round: return true
        case .flatRight: return absoluteRow % 2 == 1
        case .flatLeft: return absoluteRow % 2 == 0
        }
    }
    var rightSide: Bool {
        direction == .round || ((((repeatNumber - 1) * rows + currentRow) % 2 == 1) == rowOneIsRightSide)
    }

    func symbol(row: Int, column: Int) -> ChartSymbol? {
        let index = (row - 1) * columns + column
        guard cells.indices.contains(index) else { return nil }
        return legend.first { $0.id == cells[index] }
    }

    var activeColumns: [Int] {
        let ordered = rightToLeft ? Array((0..<columns).reversed()) : Array(0..<columns)
        return ordered.filter { symbol(row: currentRow, column: $0)?.noStitch != true }
    }
    var currentColumn: Int? {
        guard activeColumns.indices.contains(currentStitch), !finished else { return nil }
        return activeColumns[currentStitch]
    }
    var currentInstruction: String? {
        guard detectionReviewed != false, let column = currentColumn,
            let symbol = symbol(row: currentRow, column: column)
        else { return nil }
        let text = rightSide ? symbol.instruction : symbol.wrongSideInstruction
        return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text
    }

    mutating func advanceRow(repeatGoal goal: Int? = nil) {
        guard !finished else { return }
        currentStitch = 0
        if currentRow < rows {
            currentRow += 1
        } else if repeats && repeatNumber < min(999_999, goal ?? .max) {
            currentRow = 1
            repeatNumber += 1
        } else {
            finished = true
        }
    }

    /// Returns false for an unknown symbol or missing WS instruction. The user
    /// can still track an untranscribed image using the explicit Next row button.
    @discardableResult mutating func advanceStitch(repeatGoal goal: Int? = nil) -> Bool {
        guard currentInstruction != nil else { return false }
        if currentStitch + 1 < activeColumns.count { currentStitch += 1 } else { advanceRow(repeatGoal: goal) }
        return true
    }

    mutating func previousRow() {
        currentStitch = 0
        if finished {
            finished = false
        } else if currentRow > 1 {
            currentRow -= 1
        } else if repeatNumber > 1 {
            repeatNumber -= 1
            currentRow = rows
        }
    }

    func validate() throws {
        guard (1...100).contains(rows), (1...100).contains(columns), cells.count == rows * columns,
            (1...rows).contains(currentRow), (0...columns).contains(currentStitch),
            (1...999_999).contains(repeatNumber), (0...999).contains(repeatGoal ?? 0),
            Set(legend.map(\.id)).count == legend.count
        else {
            throw PurlError.message("Invalid chart dimensions or progress.")
        }
        let ids = Set(legend.map(\.id))
        guard cells.allSatisfy({ $0.isEmpty || ids.contains($0) }),
            [crop.left, crop.top, crop.width, crop.height].allSatisfy({ $0.isFinite }),
            crop.left >= 0, crop.top >= 0, crop.width > 0, crop.height > 0,
            crop.left + crop.width <= 1.001, crop.top + crop.height <= 1.001
        else {
            throw PurlError.message("Invalid chart crop or stitch symbol.")
        }
    }
}
