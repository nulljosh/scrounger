import XCTest

/// Walks through what only the app can do, on real listings, and takes a picture of each step.
final class Shots: XCTestCase {
    func snap(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a)
    }

    func testPlanABuy() {
        let app = XCUIApplication(); app.launch()
        let agree = app.buttons["Agree"]
        if agree.waitForExistence(timeout: 10) { snap("1-terms"); agree.tap() }
        let save = app.buttons["Save listing"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 60), "listings load")
        snap("2-browse")
        app.cells.containing(.button, identifier: "Save listing").firstMatch.tap()
        let plan = app.buttons["Plan this buy"]
        XCTAssertTrue(plan.waitForExistence(timeout: 20)); plan.tap()
        let ok = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        if ok.waitForExistence(timeout: 5) { ok.tap() }
        XCTAssertTrue(app.staticTexts["Your plan"].waitForExistence(timeout: 10))
        app.buttons["Messaged"].tap()
        let offer = app.textFields["Your offer"]; offer.tap(); offer.typeText("40")
        app.swipeUp(); snap("3-plan")
        app.switches["Pickup"].firstMatch.switches.firstMatch.tap()
        snap("4-pickup")
        app.tabBars.buttons["Saved"].tap(); sleep(2); snap("5-saved")
        app.tabBars.buttons["Browse"].tap()
        if app.navigationBars.buttons.firstMatch.exists { app.navigationBars.buttons.firstMatch.tap() }
        let map = app.buttons["Map"].firstMatch
        if map.waitForExistence(timeout: 5) { map.tap(); sleep(5); snap("6-map") }
    }
}
