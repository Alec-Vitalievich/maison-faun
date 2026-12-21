import ActivityKit
import Foundation
import SwiftUI

struct KnittingActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var projectName: String
        var counterID: String
        var counterName: String
        var count: Int
        var counterPosition: String
        var accumulated: TimeInterval
        var startedAt: Date?
        var reminder: String? = nil
        var simpleTimer: Bool? = nil
        var snapshotElapsed: TimeInterval? = nil
        var snapshotDate: Date? = nil
        var lastTapDate: Date? = nil
        var lastTapDelta: Int? = nil
        var instruction: String? = nil
        var canAdvance: Bool? = nil
        var canUndo: Bool? = nil
        var isRunning: Bool { startedAt != nil }
        var timerOrigin: Date? {
            guard let start = startedAt, start.timeIntervalSince1970.isFinite, accumulated.isFinite else { return nil }
            return start.addingTimeInterval(-min(315_576_000, max(0, accumulated)))
        }
    }
    var projectID: String
}

// Native paths keep the portrait self-contained in every widget presentation.
struct FaunPortrait: View {
    private let ink = Color(red: 0.24, green: 0.14, blue: 0.16)
    private let wash = Color(red: 0.86, green: 0.76, blue: 0.70)
    private let petal = Color(red: 0.96, green: 0.70, blue: 0.76)

    private var silhouette: Path {
        Path { path in
            path.move(to: CGPoint(x: 32, y: 37))
            path.addCurve(to: CGPoint(x: 18, y: 8), control1: CGPoint(x: 15, y: 34), control2: CGPoint(x: 17, y: 20))
            path.addQuadCurve(to: CGPoint(x: 42, y: 30), control: CGPoint(x: 36, y: 16))
            path.addQuadCurve(to: CGPoint(x: 61, y: 31), control: CGPoint(x: 50, y: 27))
            path.addQuadCurve(to: CGPoint(x: 87, y: 13), control: CGPoint(x: 71, y: 15))
            path.addQuadCurve(to: CGPoint(x: 68, y: 42), control: CGPoint(x: 85, y: 36))
            path.addCurve(to: CGPoint(x: 53, y: 78), control1: CGPoint(x: 75, y: 64), control2: CGPoint(x: 59, y: 66))
            path.addCurve(to: CGPoint(x: 30, y: 81), control1: CGPoint(x: 48, y: 92), control2: CGPoint(x: 33, y: 93))
            path.addCurve(to: CGPoint(x: 32, y: 37), control1: CGPoint(x: 27, y: 64), control2: CGPoint(x: 15, y: 55))
        }
    }

    private var lashes: Path {
        Path { p in
            p.move(to: CGPoint(x: 25, y: 53))
            p.addQuadCurve(to: CGPoint(x: 36, y: 60), control: CGPoint(x: 29, y: 60))
            p.move(to: CGPoint(x: 31, y: 60))
            p.addLine(to: CGPoint(x: 28, y: 63))
            p.move(to: CGPoint(x: 47, y: 62))
            p.addQuadCurve(to: CGPoint(x: 62, y: 53), control: CGPoint(x: 57, y: 63))
            p.move(to: CGPoint(x: 53, y: 62))
            p.addLine(to: CGPoint(x: 55, y: 65))
            p.move(to: CGPoint(x: 58, y: 59))
            p.addLine(to: CGPoint(x: 62, y: 61))
            p.move(to: CGPoint(x: 27, y: 21))
            p.addQuadCurve(to: CGPoint(x: 35, y: 34), control: CGPoint(x: 33, y: 26))
            p.move(to: CGPoint(x: 77, y: 23))
            p.addLine(to: CGPoint(x: 66, y: 34))
        }
    }

    var body: some View {
        GeometryReader { g in
            let k = min(g.size.width, g.size.height) / 100
            ZStack(alignment: .topLeading) {
                silhouette.fill(wash)
                silhouette.stroke(ink, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                Ellipse().fill(petal).frame(width: 13, height: 8).offset(x: 48, y: 65)
                Ellipse().fill(ink).frame(width: 12, height: 8).offset(x: 33, y: 78)
                lashes.stroke(ink, style: StrokeStyle(lineWidth: 3.4, lineCap: .round))
                ForEach(0..<5, id: \.self) { i in
                    Ellipse().fill(petal).overlay(Ellipse().stroke(ink, lineWidth: 1.5))
                        .frame(width: 9, height: 13).rotationEffect(.degrees(Double(i) * 72), anchor: .bottom)
                        .offset(x: 61, y: 24)
                }
                Circle().fill(ink).frame(width: 5, height: 5).offset(x: 63, y: 34)
            }.frame(width: 100, height: 100, alignment: .topLeading)
                .scaleEffect(k, anchor: .topLeading)
        }
    }
}

struct FaunLace: View {
    var small = false
    var body: some View {
        let thread = Color(red: 0.65, green: 0.41, blue: 0.50)
        let trim = Valenciennes(small: small)
        ZStack {
            trim.stroke(Color.white.opacity(0.95), lineWidth: small ? 1 : 1.6)
            trim.stroke(thread.opacity(0.56), style: StrokeStyle(lineWidth: small ? 0.4 : 0.58, lineCap: .round))
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

private struct Valenciennes: Shape {
    let small: Bool
    func path(in rect: CGRect) -> Path {
        let depth: CGFloat = small ? 4 : 9
        let box = rect.insetBy(dx: depth + 1, dy: depth + 1)
        guard box.width > 4, box.height > 4 else { return Path() }
        let radius = min(small ? CGFloat(6) : 14, min(box.width, box.height) / 2)
        var lace = Path(roundedRect: box, cornerRadius: radius)
        // Bend the fan motifs along the seam, including the four quarter circles.
        for side in 0..<4 {
            let length = (side.isMultiple(of: 2) ? box.width : box.height) - 2 * radius
            let span = length + radius * .pi / 2
            let count = max(1, Int((span / (depth * 2.35)).rounded()))
            let pitch = span / CGFloat(count)
            let origins = [CGPoint(x: box.minX, y: box.minY), CGPoint(x: box.maxX, y: box.minY),
                           CGPoint(x: box.maxX, y: box.maxY), CGPoint(x: box.minX, y: box.maxY)]
            let origin = origins[side]
            let transform = CGAffineTransform(translationX: origin.x, y: origin.y).rotated(by: CGFloat(side) * .pi / 2)
            for i in 0..<count {
                func point(_ u: CGFloat, _ v: CGFloat) -> CGPoint {
                    let s = (CGFloat(i) + u) * pitch
                    let d = depth * v
                    if s <= length { return CGPoint(x: radius + s, y: -d).applying(transform) }
                    let a = (s - length) / radius
                    let r = radius + d
                    return CGPoint(x: length + radius + r * sin(a), y: radius - r * cos(a)).applying(transform)
                }
                for h: CGFloat in [0.82, 0.98] {
                    lace.move(to: point(0, 0))
                    for j in 1...16 {
                        let u = CGFloat(j) / 16
                        lace.addLine(to: point(u, h * sin(.pi * u)))
                    }
                }
                for j in -1...1 {
                    let x = 0.5 + CGFloat(j) * 0.21
                    let y: CGFloat = j == 0 ? 0.81 : 0.62
                    lace.move(to: point(0.5, 0))
                    lace.addQuadCurve(to: point(x, y), control: point(x - 0.15, 0.43))
                    lace.addQuadCurve(to: point(0.5, 0), control: point(x + 0.15, 0.43))
                }
            }
        }
        return lace
    }
}
