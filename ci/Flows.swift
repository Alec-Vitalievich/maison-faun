import XCTest

final class Flows: XCTestCase {
    let app = XCUIApplication(bundleIdentifier: "com.yourname.purlbloom")
    override func setUp() {
        continueAfterFailure = false
        app.launchArguments = ["-UITest"]
        app.launch()
    }
    override func tearDown() {
        let test = name.filter { $0.isLetter || $0.isNumber }
        shot("end-" + test)
        if (testRun?.failureCount ?? 0) > 0 {
            try? app.debugDescription.write(toFile: "/tmp/faun/tree-\(test).log", atomically: true, encoding: .utf8)
        }
    }

    func shot(_ name: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/faun/shots/\(name).png"))
    }
    func find(_ text: String, _ type: XCUIElement.ElementType = .button, contains: Bool = false) -> XCUIElement {
        app.descendants(matching: type).matching(NSPredicate(format: contains ? "label CONTAINS %@" : "label == %@", text)).firstMatch
    }
    func drag(from: CGFloat, to: CGFloat) {
        let a = app.coordinate(withNormalizedOffset: CGVector(dx: 0.025, dy: from))
        a.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.025, dy: to)), withVelocity: .default, thenHoldForDuration: 0.1)
    }
    /// Scrolls along the page margin until the element is well inside the screen.
    @discardableResult func reach(_ e: XCUIElement, up: Bool = false, tries: Int = 25) -> XCUIElement {
        var last: CGFloat?
        for _ in 0..<tries {
            // With the keyboard up, only the part above it can be touched. The Done button sits just over it.
            let keys = app.keyboards.firstMatch
            let typing = keys.exists && keys.frame.height > 0
            let h = typing ? (keys.frame.minY - 60) / 0.86 : app.frame.height
            let reach = typing ? 0.55 : 0.7
            if e.exists, e.isHittable, e.frame.midY > h * 0.13, e.frame.midY < h * 0.86 { return e }
            // The page can't scroll any further, so this is as good as it gets.
            if e.exists, e.isHittable, let y = last, abs(y - e.frame.midY) < 1, e.frame.maxY < h * 0.97 { return e }
            last = e.exists ? e.frame.midY : nil
            let above = e.exists && e.frame.height > 0 ? e.frame.midY < h * 0.13 : up
            above ? drag(from: reach - 0.3, to: reach) : drag(from: reach, to: reach - 0.3)
        }
        XCTFail("Can't reach \(e)")
        return e
    }
    func tap(_ text: String, contains: Bool = false, up: Bool = false) {
        let e = find(text, contains: contains)
        _ = e.waitForExistence(timeout: 24)
        reach(e, up: up).tap()
    }
    func see(_ text: String, _ wait: Double = 30) {
        XCTAssertTrue(find(text, .staticText, contains: true).waitForExistence(timeout: wait), "Not shown: \(text)")
    }
    func openProject() {
        tap("Continue knitting")
        XCTAssertTrue(find("Section", contains: true).waitForExistence(timeout: 40))
    }

    // MARK: 2.8.0
    func addSampler(_ prefix: String) {
        tap("Scan pattern")
        tap("Try the Blossom Sampler")
        XCTAssertTrue(app.navigationBars["Check charts"].waitForExistence(timeout: 480))
        shot(prefix + "-check-charts")
        for (n, rows) in [4, 8].enumerated() {
            tap("12 stitches × \(rows) rows", contains: true)
            XCTAssertTrue(app.staticTexts["Drag the two rings", contains: true, in: app].waitForExistence(timeout: 80))
            shot(prefix + "-line-up-\(n)")
            let confirm = find("Confirm 12 × \(rows) grid")
            reach(confirm)
            shot(prefix + "-confirm-\(n)")
            confirm.tap()
            sleep(1)
        }
        let done = find("I checked all 2 charts", .switch)
        reach(done)
        done.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        tap("Review instructions")
        XCTAssertTrue(app.navigationBars["Check sections"].waitForExistence(timeout: 40))
        shot(prefix + "-check-sections")
        tap("Create project")
        XCTAssertTrue(find("+10").waitForExistence(timeout: 80))
    }
    func testSeed() {
        addSampler("280")
        reach(find("+10")).tap()
        find("+10").tap()
        for _ in 0..<4 { find("+1").tap() }
        tap("Next section")
        for _ in 0..<4 { tap("Complete current row") }
        tap("Next section")
        for _ in 0..<6 { tap("Complete current row") }
        shot("280-desk")
    }
    func testKnitMore() {
        shot("280-home")
        openProject()
        tap("Complete current row")
        shot("280-desk-2")
    }

    // MARK: 2.9.0
    func testOpensAfterUpdate() {
        sleep(3)
        shot("290-home")
        openProject()
        sleep(2)
        shot("290-desk")
    }
    func testReadAloud() {
        openProject()
        reach(find("Read aloud"))
        shot("290-read-aloud")
        find("Read aloud").tap()
        let stop = find("Stop")
        let spoke = stop.waitForExistence(timeout: 16)
        print("SPOKE", spoke)
        XCTAssertTrue(find("Read aloud").waitForExistence(timeout: 160), "Stuck on Stop")
        find("Every row").tap()
        find("Complete current row").tap()
        find("Undo one row").tap()
        find("Complete current row").tap()
        find("Undo one row").tap()
        XCTAssertTrue(find("Read aloud").waitForExistence(timeout: 160), "Stuck after quick taps")
        find("Every row").tap()
    }
    func fill(_ label: String, _ text: String) {
        let field = find(label, .textField)
        reach(field).tap()
        field.typeText(text)
        XCTAssertEqual(field.value as? String, text, "Lost focus while typing \(label)")
    }
    func testCalculator() {
        reach(find("Calculator"))
        shot("290-home-tiles")
        find("Calculator").tap()
        fill("Stitches", "22")
        fill("Rows (optional)", "30")
        fill("Width", "50")
        see("110 stitches")
        fill("Stitch pattern: multiple of", "8")
        fill("plus", "2")
        see("114 stitches")
        fill("Length", "20")
        see("60 rows")
        shot("290-calculator-keyboard")
        find("Done").tap()
        shot("290-calculator")
        fill("Pattern’s stitches over 10 cm", "18")
        fill("Pattern’s stitch count", "90")
        see("for the same width")
        find("Done").tap()
        shot("290-calculator-compare")
        tap("Save with Blossom Sampler", up: true)
        see("Saved with Blossom Sampler")
        app.navigationBars.buttons.firstMatch.tap()
        tap("Calculator")
        XCTAssertEqual(find("Stitches", .textField).value as? String, "22")
        find("Shape evenly").tap()
        fill("Stitches now", "80")
        fill("Stitches after", "90")
        see("K4, M1, (K8, M1) 9 times, K4")
        find("Done").tap()
        shot("290-shape-evenly")
    }
    func testStashUpdate() {
        openProject()
        tap("Do I have enough yarn?", contains: true)
        let change = find("Change to 92 g")
        XCTAssertTrue(change.waitForExistence(timeout: 32))
        reach(change)
        shot("290-stash-update")
        change.tap()
        XCTAssertTrue(change.waitForNonExistence(timeout: 20))
        app.tabBars.buttons["Stash"].tap()
        XCTAssertTrue(find("92 g", .any, contains: true).waitForExistence(timeout: 20))
        shot("290-stash")
    }
    func testProgressChart() {
        app.tabBars.buttons["Progress"].tap()
        find("Rows").tap()
        let hint = find("Tap or drag to a day", .staticText, contains: true)
        reach(hint)
        let y = hint.frame.minY - 80
        func at(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y))
        }
        let w = app.frame.width
        at(w * 0.35, y).press(forDuration: 0.05, thenDragTo: at(w * 0.8, y), withVelocity: .slow, thenHoldForDuration: 0.2)
        XCTAssertTrue(hint.waitForNonExistence(timeout: 16), "Dragging chose nothing")
        let totals = app.staticTexts.matching(NSPredicate(format: "label CONTAINS '  ·  ' AND label CONTAINS 'project'")).firstMatch
        let dragged = totals.label
        shot("290-progress-dragged")
        at(w * 0.3, y).tap()
        sleep(1)
        XCTAssertNotEqual(totals.label, dragged, "Tapping no longer chooses")
        let tapped = totals.label
        at(w * 0.35, y).press(forDuration: 0.05, thenDragTo: at(w * 0.8, y), withVelocity: .slow, thenHoldForDuration: 0.2)
        XCTAssertNotEqual(totals.label, tapped, "Dragging doesn't move the choice")
        let before = totals.frame.minY
        at(w * 0.5, y).press(forDuration: 0.05, thenDragTo: at(w * 0.5, y - 200), withVelocity: .default, thenHoldForDuration: 0.1)
        XCTAssertNotEqual(totals.frame.minY, before, "The page doesn't scroll from the chart")
    }
    func close() { app.navigationBars.buttons.matching(NSPredicate(format: "label IN {'Cancel', 'Done'}")).firstMatch.tap(); sleep(1) }
    func back() { app.navigationBars.buttons.firstMatch.tap(); sleep(1) }
    func testForms() { forms("293") }
    func testFormsDark() { forms("293-dark") }
    func forms(_ p: String) {
        openProject()
        find("Section 3 of 5").tap()
        XCTAssertTrue(app.navigationBars["Sections"].waitForExistence(timeout: 20))
        shot(p + "-sections")
        close()
        app.navigationBars.buttons["More"].firstMatch.tap()
        let details = find("Project details & timer")
        XCTAssertTrue(details.waitForExistence(timeout: 20))
        details.tap()
        XCTAssertTrue(app.navigationBars["Project details"].waitForExistence(timeout: 20))
        shot(p + "-details")
        close()
        tap("Pattern & step guide", contains: true)
        XCTAssertTrue(app.navigationBars["Pattern & guide"].waitForExistence(timeout: 20))
        sleep(1)
        shot(p + "-guide")
        back()
        tap("Chart studio", contains: true)
        tap("Add chart")
        XCTAssertTrue(app.navigationBars["New chart"].waitForExistence(timeout: 20))
        shot(p + "-new-chart")
        close()
        tap("Chart A", contains: true)
        tap("Edit grid & legend")
        XCTAssertTrue(app.navigationBars["Edit chart"].waitForExistence(timeout: 20))
        shot(p + "-edit-chart")
        let menu = find("Direction")
        reach(menu)
        XCTAssertEqual(menu.value as? String, "Flat: row 1 right to left")
        shot(p + "-direction")
        menu.tap()
        let round = find("Every row right to left")
        XCTAssertTrue(round.waitForExistence(timeout: 10))
        shot(p + "-direction-open")
        round.tap()
        sleep(1)
        XCTAssertEqual(menu.value as? String, "Every row right to left")
        close()
    }
    func testAddPattern() { addSampler("290") }
    func testDarkMarks() {
        tap("Continue knitting")
        tap("Chart studio", contains: true)
        tap("Dark yarn", contains: true)
        sleep(1)
        shot("290-dark-marks")
        tap("Edit grid & legend")
        sleep(1)
        shot("290-dark-legend")
    }
    func tour(_ prefix: String) {
        sleep(2)
        shot(prefix + "-home")
        reach(find("Calculator"))
        shot(prefix + "-tiles")
        find("Calculator").tap()
        sleep(1)
        shot(prefix + "-calculator")
        find("Shape evenly").tap()
        shot(prefix + "-shape")
        app.navigationBars.buttons.firstMatch.tap()
        tap("Continue knitting", up: true)
        sleep(1)
        reach(find("Every row"))
        shot(prefix + "-read-aloud")
    }
    func testLooksDark() { tour("dark") }
    func testLooksLarge() { tour("large") }
}

extension XCUIElementQuery {
    subscript(_ text: String, contains contains: Bool, in app: XCUIApplication) -> XCUIElement {
        matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }
}
