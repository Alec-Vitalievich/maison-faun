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

// Repeated scallops and eyelets follow the same rounded seam in both targets.
struct FaunLace: View {
    var small = false
    var body: some View {
        let width: CGFloat = small ? 4 : 9
        let radius: CGFloat = small ? 9 : 22
        let seam = RoundedRectangle(cornerRadius: radius, style: .circular)
        let rose = Color(red: 0.66, green: 0.37, blue: 0.48)
        let cream = Color(red: 1, green: 0.975, blue: 0.94)
        ZStack {
            seam.stroke(
                rose.opacity(0.8), style: StrokeStyle(lineWidth: width + 1, lineCap: .round, dash: [0.1, width + 0.6]))
            seam.stroke(cream, style: StrokeStyle(lineWidth: width, lineCap: .round, dash: [0.1, width + 0.6]))
            seam.stroke(
                rose.opacity(0.76),
                style: StrokeStyle(lineWidth: width * 0.32, lineCap: .round, dash: [0.1, width + 0.6]))
            seam.inset(by: width * 0.45).stroke(rose.opacity(0.65), lineWidth: 0.7)
            if !small {
                seam.inset(by: 7).stroke(
                    rose.opacity(0.55), style: StrokeStyle(lineWidth: 0.9, lineCap: .round, dash: [2, 3]))
            }
        }.padding(width * 0.5 + 0.5).allowsHitTesting(false).accessibilityHidden(true)
    }
}
