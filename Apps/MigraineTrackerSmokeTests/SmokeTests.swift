// XCUITest is the one place XCTest is used: only it drives the built app in the simulator.
import XCTest

final class SmokeTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    // A fresh install hasn't been through the onboarding, so its first page comes first: Next
    // through the three that explain, then "Not now" for motion access (or Next, should the
    // simulator report it answered already) and for the location, so nothing is asked and the app
    // goes on without either, then "Not now" on the last page, leaving usage analytics off. The simulator has no barometer, so the home screen then waits for the
    // weather; the pressure element is there in every state the screen can be in. "I have a migraine" logs one,
    // sealed under the data key the Keychain keeps (the simulator build's entitlements let it), and
    // Undo takes it back. The bar along the bottom then goes to History, whose log the undone
    // migraine leaves empty, Settings, where usage analytics shows off, and back Home, each found
    // by its VoiceOver label.
    @MainActor
    func testAMigraineIsLoggedAndUndoneAndTheBarGoesThroughEveryScreenAndBack() {
        let app = XCUIApplication()
        app.launch()

        XCTAssertTrue(app.staticTexts["Weather is a common migraine trigger"].waitForExistence(timeout: 30))
        for _ in 0 ..< 3 {
            app.buttons["Next"].tap()
        }
        let motionNotNow = app.buttons["Not now"]
        if motionNotNow.waitForExistence(timeout: 10) {
            motionNotNow.tap()
        } else {
            app.buttons["Next"].tap()
        }
        XCTAssertTrue(app.buttons["Allow location"].waitForExistence(timeout: 10))
        app.buttons["Not now"].tap()
        XCTAssertTrue(app.buttons["Share how I use Headfront"].waitForExistence(timeout: 10))
        app.buttons["Not now"].tap()
        let pressure = app.descendants(matching: .any)["pressure"]
        XCTAssertTrue(pressure.waitForExistence(timeout: 30))

        app.buttons["I have a migraine"].tap()
        let migraineLog = app.staticTexts["migraineLog"]
        XCTAssertTrue(migraineLog.waitForExistence(timeout: 30))
        XCTAssertTrue(migraineLog.label.hasPrefix("Migraine logged at "), migraineLog.label)
        app.buttons["Undo the migraine just logged"].tap()
        XCTAssertTrue(app.staticTexts["Migraine removed"].waitForExistence(timeout: 10))

        app.buttons["History"].tap()
        let emptyLog = app.staticTexts["No migraines logged yet. Tap \"I have a migraine\" on Home when one starts."]
        XCTAssertTrue(emptyLog.waitForExistence(timeout: 10))

        app.buttons["Settings"].tap()
        XCTAssertTrue(app.buttons["Inches of mercury"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Hectopascals"].exists)
        // Below the other settings: SwiftUI leaves a row that hasn't scrolled into view out of
        // what XCUITest sees.
        // The row's toggle trait makes it a switch to XCUITest, not a button.
        let analyticsSwitch = app.switches["analyticsSwitch"]
        for _ in 0 ..< 8 where !analyticsSwitch.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(analyticsSwitch.exists)
        let analyticsValue = analyticsSwitch.value as? String
        XCTAssertTrue(analyticsValue == "Off" || analyticsValue == "0", analyticsValue ?? "no value")

        app.buttons["Home"].tap()
        XCTAssertTrue(pressure.waitForExistence(timeout: 10))
        XCTAssertEqual(app.state, .runningForeground)
    }
}
