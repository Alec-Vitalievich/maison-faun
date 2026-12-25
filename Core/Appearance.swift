import Foundation

/// Colours and lettering chosen in Settings. Saved with your data and included in backups.
struct Appearance: Codable, Hashable {
    enum Theme: String, Codable, CaseIterable {
        case rose = "Rose"
        case lavender = "Lavender"
        case sky = "Sky"
        case sage = "Sage"
        case honey = "Honey"
        case cocoa = "Cocoa"
        case mist = "Mist"
        case custom = "My colour"

        var seed: String {
            switch self {
            case .rose, .custom: return "D9708F"
            case .lavender: return "8E78C8"
            case .sky: return "5B93C7"
            case .sage: return "6E9E7A"
            case .honey: return "D6A03C"
            case .cocoa: return "A1765A"
            case .mist: return "8B8F98"
            }
        }
    }
    enum TextFont: String, Codable, CaseIterable {
        case handwritten = "Handwritten"
        case rounded = "Rounded"
        case plain = "Plain"
        case serif = "Book"
    }
    enum HeadingFont: String, Codable, CaseIterable {
        case script = "Script"
        case matching = "Match the text"
    }
    enum Mode: String, Codable, CaseIterable {
        case automatic = "Automatic"
        case light = "Light"
        case dark = "Dark"
    }
    static let sizes = 0.85...1.3

    var theme = Theme.rose
    var customColour: String? = nil
    var text = TextFont.handwritten
    var headings = HeadingFont.script
    var size = 1.0
    var mode = Mode.automatic

    var palette: Palette {
        switch theme {
        case .rose: return .rose
        case .custom: return customColour.map(Palette.init(seed:)) ?? .rose
        default: return Palette(seed: theme.seed)
        }
    }
    func validate() throws {
        guard size.isFinite, Self.sizes.contains(size), customColour.map({ RGB(hex: $0) != nil }) ?? true else {
            throw PurlError.message("Check the colour and text size in Settings.")
        }
    }
}

struct RGB: Equatable {
    var r: Double
    var g: Double
    var b: Double

    init(r: Double, g: Double, b: Double) {
        self.r = r
        self.g = g
        self.b = b
    }
    init?(hex: String) {
        let hex = hex.replacingOccurrences(of: "#", with: "")
        guard hex.count == 6, let value = UInt32(hex, radix: 16) else { return nil }
        self.init(
            r: Double((value >> 16) & 255) / 255, g: Double((value >> 8) & 255) / 255, b: Double(value & 255) / 255)
    }
    init(hue: Double, saturation: Double, lightness: Double) {
        func channel(_ n: Double) -> Double {
            let k = (n + hue * 12).truncatingRemainder(dividingBy: 12)
            return lightness - saturation * min(lightness, 1 - lightness) * max(-1, min(k - 3, 9 - k, 1))
        }
        self.init(r: channel(0), g: channel(8), b: channel(4))
    }
    var hex: String {
        [r, g, b].map { String(format: "%02X", Int((min(1, max(0, $0)) * 255).rounded())) }.joined()
    }
    var hueAndSaturation: (hue: Double, saturation: Double) {
        let high = max(r, g, b)
        let low = min(r, g, b)
        let range = high - low
        guard range > 0.001 else { return (0, 0) }
        let light = (high + low) / 2
        let hue: Double
        if high == r {
            hue = ((g - b) / range + 6).truncatingRemainder(dividingBy: 6)
        } else if high == g {
            hue = (b - r) / range + 2
        } else {
            hue = (r - g) / range + 4
        }
        return (hue / 6, min(1, range / max(0.001, 1 - abs(2 * light - 1))))
    }
    var luminance: Double {
        func linear(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }
    func contrast(_ other: RGB) -> Double {
        let a = luminance
        let b = other.luminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }
}

/// Every shade the app uses, worked out from one colour so that words stay readable on it.
struct Palette: Equatable {
    var soft: String
    var pale: String
    var faint: String
    var medium: String
    var strong: String
    var strongDark: String
    var deep: String
    var onSoft: String
    var ink: String
    var inkDark: String
    var card: String
    var cardDark: String
    var page: String
    var pageDark: String

    static let onDeep = "FFF9FB"
    static let rose = Palette(
        soft: "F8CDDB", pale: "F2D7E1", faint: "EFE4E9", medium: "C8909C", strong: "B95677", strongDark: "B95677", deep: "87445D",
        onSoft: "582D3E", ink: "5C3347", inkDark: "FADBE8", card: "FFFCFD", cardDark: "292126", page: "FFF3F7",
        pageDark: "171217")
}

extension Palette {
    init(seed: String) {
        let (hue, full) = (RGB(hex: seed) ?? RGB(r: 0.85, g: 0.44, b: 0.56)).hueAndSaturation
        let strength = min(full, 0.75)
        func shade(_ saturation: Double, _ lightness: Double) -> RGB {
            RGB(hue: hue, saturation: strength * saturation, lightness: lightness)
        }
        /// Moves the lightness until the pair can be read together.
        func readable(_ saturation: Double, from start: Double, by step: Double, on other: RGB, at least: Double) -> RGB {
            var light = start
            while shade(saturation, light).contrast(other) < least, (0.05...0.95).contains(light) { light += step }
            return shade(saturation, light)
        }
        let white = RGB(r: 1, g: 1, b: 1)
        let onSoft = shade(0.55, 0.22)
        self.init(
            soft: shade(1, 0.88).hex, pale: shade(0.8, 0.9).hex, faint: shade(0.4, 0.92).hex,
            medium: readable(0.6, from: 0.68, by: 0.01, on: onSoft, at: 4.6).hex,
            strong: readable(0.8, from: 0.56, by: -0.01, on: white, at: 4.1).hex,
            strongDark: readable(0.8, from: 0.52, by: 0.01, on: shade(0.2, 0.08), at: 4.5).hex,
            deep: readable(0.7, from: 0.42, by: -0.01, on: RGB(hex: Self.onDeep)!, at: 5.5).hex,
            onSoft: onSoft.hex, ink: shade(0.5, 0.235).hex, inkDark: shade(0.8, 0.92).hex, card: shade(1, 0.994).hex,
            cardDark: shade(0.2, 0.145).hex, page: shade(1, 0.968).hex, pageDark: shade(0.2, 0.08).hex)
    }
}
