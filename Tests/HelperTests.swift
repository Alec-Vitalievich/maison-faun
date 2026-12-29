import XCTest
#if SWIFT_PACKAGE
@testable import PurlBloomCore
#else
@testable import PurlBloom
#endif

/// Gauge, even shaping, rows read aloud and yarn taken off the stash.
final class HelperTests: XCTestCase {
    func testGaugeTurnsSizesIntoStitches() throws {
        let gauge = KnittingGauge(stitches: 22, rows: 30)
        XCTAssertEqual(gauge.castOn(centimetres: 50), 110)
        XCTAssertEqual(gauge.castOn(centimetres: 50, multiple: 8, plus: 2), 114)
        XCTAssertEqual(gauge.castOn(centimetres: 1, multiple: 8, plus: 2), 10)
        XCTAssertNil(gauge.castOn(centimetres: 0))
        XCTAssertNil(gauge.castOn(centimetres: .infinity))
        XCTAssertEqual(gauge.centimetres(stitches: 110), 50, accuracy: 1e-9)
        XCTAssertEqual(gauge.rowCount(centimetres: 20), 60)
        XCTAssertNil(KnittingGauge(stitches: 22).rowCount(centimetres: 20))
        XCTAssertFalse(KnittingGauge(stitches: 0).isValid)
        XCTAssertFalse(KnittingGauge(stitches: .nan).isValid)
    }

    func testReadsPrintedGaugeAndLengths() throws {
        XCTAssertEqual(KnittingGauge.printed(in: "Gauge: 22 sts x 30 rows = 10 x 10 cm in stockinette"), KnittingGauge(stitches: 22, rows: 30))
        XCTAssertEqual(KnittingGauge.printed(in: "Tension 18 stitches = 10 cm\n24 rows"), KnittingGauge(stitches: 18, rows: 24))
        XCTAssertNil(KnittingGauge.printed(in: "Cast on 84 sts. Work 10 cm in rib."))
        XCTAssertNil(KnittingGauge.printed(in: "Gauge: 22 sts = 10 cm\nGauge: 18 sts = 10 cm"), "Two gauges: ask, don’t guess")
        XCTAssertEqual(try XCTUnwrap(KnittingGauge.centimetres(in: "20 cm")), 20)
        XCTAssertEqual(try XCTUnwrap(KnittingGauge.centimetres(in: "5½ inches")), 13.97, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(KnittingGauge.centimetres(in: "2 in")), 5.08, accuracy: 0.001)
        XCTAssertNil(KnittingGauge.centimetres(in: "20 (22, 24) cm"))
    }

    func testRowsForASectionMeasuredByLength() {
        var project = KnittingProject(name: "Hat")
        project.pattern = PatternGuide(
            filename: "a.pdf", displayName: "A", pages: [],
            steps: [GuideStep(title: "Body", instruction: "Work in stockinette until it measures 20 cm.", pageNumber: 1)], warnings: [])
        XCTAssertNil(project.rowsForLength)
        project.gauge = KnittingGauge(stitches: 22, rows: 30)
        XCTAssertEqual(project.rowsForLength, 60)
        project.pattern?.steps[0].rowGoal = 40
        XCTAssertNil(project.rowsForLength)
    }

    /// Works the instruction and counts the stitches used and left.
    private func work(_ plan: EvenShaping) -> (used: Int, left: Int) {
        let knit = plan.parts.reduce(0) { $0 + $1.knit * $1.times } + plan.end
        let shaped = plan.parts.reduce(0) { $0 + $1.times }
        return plan.increasing ? (knit, knit + shaped) : (knit + 2 * shaped, knit + shaped)
    }

    func testShapingAlwaysAddsUp() throws {
        for start in 1...60 {
            for finish in 1...130 {
                for round in [true, false] {
                    guard let plan = EvenShaping(from: start, to: finish, inTheRound: round) else { continue }
                    let result = work(plan)
                    XCTAssertEqual(result.used, start, "\(start) to \(finish): \(plan.text)")
                    XCTAssertEqual(result.left, finish, "\(start) to \(finish): \(plan.text)")
                    XCTAssertTrue(plan.parts.allSatisfy { $0.times > 0 && $0.knit >= 0 }, plan.text)
                    if plan.increasing { XCTAssertTrue(plan.parts.allSatisfy { $0.knit > 0 } && (round || plan.end > 0), plan.text) }
                    let interior = plan.parts.dropFirst(round ? 0 : 1).map(\.knit)
                    XCTAssertLessThanOrEqual((interior.max() ?? 0) - (interior.min() ?? 0), 1, plan.text)
                }
            }
        }
        XCTAssertEqual(try XCTUnwrap(EvenShaping(from: 80, to: 90, inTheRound: false)).text, "K4, M1, (K8, M1) 9 times, K4")
        XCTAssertEqual(try XCTUnwrap(EvenShaping(from: 80, to: 90, inTheRound: true)).text, "(K8, M1) 10 times")
        XCTAssertEqual(try XCTUnwrap(EvenShaping(from: 90, to: 80, inTheRound: true)).text, "(K7, K2tog) 10 times")
        XCTAssertNil(EvenShaping(from: 80, to: 80, inTheRound: false))
        XCTAssertNil(EvenShaping(from: 80, to: 39, inTheRound: false))
        XCTAssertNil(EvenShaping(from: 80, to: 160, inTheRound: false))
        XCTAssertNotNil(EvenShaping(from: 80, to: 159, inTheRound: false))
    }

    func testShorthandInWords() {
        XCTAssertEqual(SpokenRow.words("K3, k2tog, yo, p2, ssk"), "knit 3, knit 2 together, yarn over, purl 2, slip, slip, knit")
        XCTAssertEqual(SpokenRow.words("*K2, p2; rep from * to end."), "star knit 2, purl 2; repeat from star to end.")
        XCTAssertEqual(SpokenRow.words("k2p2 to end of rnd"), "knit 2, purl 2 to end of round")
        XCTAssertEqual(SpokenRow.words("(K8, M1) x 9, k4"), "knit 8, make 1, 9 times, knit 4")
        XCTAssertEqual(SpokenRow.words("Work in 2x2 rib, 84 sts"), "Work in 2 by 2 rib, 84 stitches")
        XCTAssertEqual(SpokenRow.words("K to last 3 sts, SM, purl"), "knit to last 3 stitches, slip marker, purl")
        XCTAssertEqual(SpokenRow.words("Work Chart A in stripes, including step 5"), "Work Chart A in stripes, including step 5")
    }

    func testSpokenRowFollowsYourPlace() throws {
        var project = KnittingProject(name: "Scarf")
        project.pattern = PatternGuide(
            filename: "a.pdf", displayName: "A", pages: [],
            steps: [
                GuideStep(title: "Lace", instruction: "Row 1: K2, yo.\nRow 2: Purl.", pageNumber: 1, rowGoal: 2),
                GuideStep(title: "Edge", instruction: "Work in garter until it measures 5 cm.", pageNumber: 1),
            ], warnings: [])
        XCTAssertEqual(project.spokenRow(), "Row 1. knit 2, yarn over.")
        project.pattern?.steps[0].rowsWorked = 1
        XCTAssertEqual(project.spokenRow(afterTap: true), "Row 2. Purl.")
        project.pattern?.steps[0].rowsWorked = 2
        XCTAssertEqual(project.spokenRow(), "Stop here. This section is done. Next: Edge.")
        let edge = project.pattern?.steps[1].id
        project.pattern?.activeStepID = edge
        XCTAssertEqual(project.spokenRow(), "Row 1. Work in garter until it measures 5 cm.")
        XCTAssertEqual(project.spokenRow(afterTap: true), "Row 1.")
        XCTAssertNil(KnittingProject(name: "No pattern").spokenRow())
    }

    func testWeighedYarnComesOffTheStash() throws {
        var data = AppData()
        var project = KnittingProject(name: "Hat")
        project.weighings = [YarnWeighing(grams: 132, counterID: project.counters[0].id, rows: 4)]
        data.projects = [project]
        XCTAssertNil(data.stashUpdates(for: project.id))
        let yarn = YarnEntry(name: "Cumulus", skeins: 3, gramsPerSkein: 50, projectID: project.id)
        data.yarns = [yarn, YarnEntry(name: "Unknown", gramsPerSkein: 0, projectID: project.id), YarnEntry(name: "Other")]
        let update = try XCTUnwrap(data.stashUpdates(for: project.id))
        XCTAssertEqual(update.grams, 132)
        XCTAssertEqual(update.yarns.map(\.name), ["Cumulus"])
        try data.setStash(yarn.id, grams: 132)
        XCTAssertEqual(try XCTUnwrap(data.yarns?[0].gramsRemaining), 132, accuracy: 1e-9)
        XCTAssertNil(data.stashUpdates(for: project.id), "Nothing left to offer")
        XCTAssertThrowsError(try data.setStash(try XCTUnwrap(data.yarns?[1].id), grams: 5))
        try data.validate()
    }

    func testOlderSavesAndBackupsStillOpen() throws {
        // Saved by 2.8.0, before projects had a gauge.
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(KnittingProject(name: "Old"))) as? [String: Any])
        old["gauge"] = nil
        let project = try JSONDecoder().decode(KnittingProject.self, from: JSONSerialization.data(withJSONObject: old))
        XCTAssertNil(project.gauge)
        var backup = try XCTUnwrap(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(PurlBackup(data: AppData(projects: [project]), pdfs: [:]))) as? [String: Any])
        for key in ["missing", "homePhoto", "storyLayouts"] { backup[key] = nil }
        let opened = try JSONDecoder().decode(PurlBackup.self, from: JSONSerialization.data(withJSONObject: backup))
        XCTAssertNil(opened.missing)
        var bad = AppData(projects: [project])
        bad.projects[0].gauge = KnittingGauge(stitches: -1)
        XCTAssertThrowsError(try bad.validate())
    }

    func testMarksStayReadable() {
        func light(_ hex: String) -> Bool { ChartSymbol(mark: "A", instruction: "", colour: hex).lightMark }
        XCTAssertTrue(light("000000") && light("1F2A44") && light("7A1E2C"))
        XCTAssertFalse(light("FFFFFF") || light("FFBDD6") || light("98C8AB"))
        XCTAssertTrue(ChartSymbol.starterLegend.allSatisfy { !$0.lightMark })
    }
}

#if canImport(UIKit) && !SWIFT_PACKAGE
    import UIKit

    /// Backups made and restored by the app itself.
    final class PhoneBackupTests: XCTestCase {
        @MainActor func testALostPhotoDoesNotStopABackup() throws {
            let store = AppStore.shared
            let settings = UserDefaults.standard
            let picture = UIGraphicsImageRenderer(size: CGSize(width: 90, height: 60)).jpegData(withCompressionQuality: 0.9) {
                UIColor.systemPink.setFill()
                $0.fill(CGRect(x: 0, y: 0, width: 60, height: 60))
            }
            func photo(_ name: String?) -> Data? { name.flatMap { try? Data(contentsOf: AppStore.mediaDirectory.appendingPathComponent($0)) } }

            let id = try store.addProject(name: "Backup test")
            try store.setCover(projectID: id, bytes: picture)
            try store.saveYarn(YarnEntry(name: "Test yarn", photoFilename: try store.saveImage(picture)))
            try picture.write(to: AppStore.homePhotoURL, options: .atomic)
            settings.set("before", forKey: AppStore.homePhotoKey)
            var design = StoryDesign()
            design.shade = 0.25
            settings.set(try JSONEncoder().encode(design), forKey: AppStore.storyLayoutKeys[0])
            let cover = try XCTUnwrap(photo(store.project(id)?.coverFilename))
            XCTAssertEqual(store.missingFiles, 0)
            let whole = try store.makeBackup()

            let lost = try XCTUnwrap(store.project(id)?.coverFilename)
            try FileManager.default.removeItem(at: AppStore.mediaDirectory.appendingPathComponent(lost))
            XCTAssertEqual(store.missingFiles, 1)
            try Data().write(to: AppStore.mediaDirectory.appendingPathComponent(lost))
            XCTAssertEqual(store.missingFiles, 1, "An empty file is as good as gone")
            let partial = try store.makeBackup()

            try FileManager.default.removeItem(at: AppStore.homePhotoURL)
            settings.set("", forKey: AppStore.homePhotoKey)
            settings.removeObject(forKey: AppStore.storyLayoutKeys[0])
            try store.restore(whole)
            XCTAssertEqual(store.missingFiles, 0)
            XCTAssertEqual(photo(store.project(id)?.coverFilename), cover, "The very same picture, not a new copy of it")
            XCTAssertEqual(try Data(contentsOf: AppStore.homePhotoURL), picture)
            XCTAssertFalse((settings.string(forKey: AppStore.homePhotoKey) ?? "").isEmpty)
            let layout = try XCTUnwrap(settings.data(forKey: AppStore.storyLayoutKeys[0]))
            XCTAssertEqual(try JSONDecoder().decode(StoryDesign.self, from: layout).shade, 0.25)

            try store.restore(partial)
            XCTAssertEqual(store.missingFiles, 1)
            XCTAssertNotNil(photo(store.data.yarns?.last?.photoFilename), "Everything else comes back")

            // A file missing without the backup saying so means the backup is damaged.
            var json = try XCTUnwrap(JSONSerialization.jsonObject(with: partial) as? [String: Any])
            json["missing"] = nil
            XCTAssertThrowsError(try store.restore(JSONSerialization.data(withJSONObject: json)))
            // Made by 2.8.0, which knew nothing of the new fields.
            json = try XCTUnwrap(JSONSerialization.jsonObject(with: whole) as? [String: Any])
            for key in ["missing", "homePhoto", "storyLayouts"] { json[key] = nil }
            try store.restore(JSONSerialization.data(withJSONObject: json))
            XCTAssertEqual(store.missingFiles, 0)
            XCTAssertTrue(FileManager.default.fileExists(atPath: AppStore.homePhotoURL.path), "Your own Home photo stays")
        }
    }
#endif
