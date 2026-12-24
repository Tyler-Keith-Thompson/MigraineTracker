// XCUITest is the one place XCTest is used: only it drives the built app in the simulator.
import XCTest

final class SmokeTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    // A fresh install hasn't been through the onboarding, so its first page comes first: Next
    // through the three that explain, then "Not now" for the location (the simulator has no
    // barometer, so there is no motion page; "Not now" on it too where there is), so nothing is asked and the app
    // goes on without either, then "Not now" on the sharing page, leaving usage analytics off, and on each page after it. The simulator has no barometer, so the home screen then waits for the
    // weather; the pressure element is there in every state the screen can be in. "I have a migraine" logs one,
    // sealed under the data key the Keychain keeps (the simulator build's entitlements let it), and
    // Undo takes it back. The bar along the bottom then goes to History, whose log (a screen of
    // its own) the undone migraine leaves empty, Settings, whose Units page offers both units and
    // whose analytics page shows sharing off, and back Home, each found by its VoiceOver label.
    @MainActor
    func testAMigraineIsLoggedAndUndoneAndTheBarGoesThroughEveryScreenAndBack() {
        let app = XCUIApplication()
        app.launch()

        XCTAssertTrue(app.staticTexts["Weather is a common migraine trigger"].waitForExistence(timeout: 30))
        for _ in 0 ..< 3 {
            app.buttons["Next"].tap()
        }
        // The simulator has no barometer, so the location page follows at once; a device with one
        // shows the motion page first.
        let allowLocation = app.buttons["Allow location"]
        if !allowLocation.waitForExistence(timeout: 10), app.buttons["Allow motion access"].exists {
            app.buttons["Not now"].tap()
        }
        XCTAssertTrue(allowLocation.waitForExistence(timeout: 10))
        app.buttons["Not now"].tap()
        XCTAssertTrue(app.buttons["Share how I use Headfront"].waitForExistence(timeout: 10))
        app.buttons["Not now"].tap()
        // Then the pages a fresh install hasn't decided: notifications, Health, the medications
        // (passed over where the simulator has no medications to share), the calendar, sync and the
        // main kind of pain, each answered "Not now" so nothing is asked.
        let laterPages = [
            "Notifications when your risk is high",
            "Your Health data, for predictions",
            "Your medications, for predictions",
            "Your calendar, how busy it is",
            "Sync with your other devices",
            "Your main kind of pain"
        ]
        for title in laterPages where app.staticTexts[title].waitForExistence(timeout: 5) {
            app.buttons["Not now"].tap()
        }
        let pressure = app.descendants(matching: .any)["pressure"]
        XCTAssertTrue(pressure.waitForExistence(timeout: 30))

        app.buttons["I have a migraine"].tap()
        let migraineLog = app.staticTexts["migraineLog"]
        XCTAssertTrue(migraineLog.waitForExistence(timeout: 30))
        XCTAssertTrue(migraineLog.label.hasPrefix("Migraine logged at "), migraineLog.label)
        app.buttons["Undo the migraine just logged"].tap()
        XCTAssertTrue(app.staticTexts["Migraine removed"].waitForExistence(timeout: 10))

        app.buttons["History"].tap()
        // The log is a screen of its own, opened from its row at the end of History.
        let logRow = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Your log'")).firstMatch
        for _ in 0 ..< 8 where !logRow.isHittable {
            app.swipeUp()
        }
        logRow.tap()
        let emptyLog = app.staticTexts["No migraines logged yet. Tap \"I have a migraine\" on Home when one starts."]
        XCTAssertTrue(emptyLog.waitForExistence(timeout: 10))

        // Settings is a list of rows, each opening its page: Units, then back, then the analytics page.
        app.buttons["Settings"].tap()
        let unitsRow = app.buttons["settingsUnits"]
        XCTAssertTrue(unitsRow.waitForExistence(timeout: 10))
        unitsRow.tap()
        XCTAssertTrue(app.buttons["Inches of mercury"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Hectopascals"].exists)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let analyticsRow = app.buttons["settingsAnalytics"]
        XCTAssertTrue(analyticsRow.waitForExistence(timeout: 10))
        analyticsRow.tap()
        // The row's toggle trait makes it a switch to XCUITest, not a button.
        let analyticsSwitch = app.switches["analyticsSwitch"]
        XCTAssertTrue(analyticsSwitch.waitForExistence(timeout: 10))
        let analyticsValue = analyticsSwitch.value as? String
        XCTAssertTrue(analyticsValue == "Off" || analyticsValue == "0", analyticsValue ?? "no value")

        app.buttons["Home"].tap()
        XCTAssertTrue(pressure.waitForExistence(timeout: 10))
        XCTAssertEqual(app.state, .runningForeground)
    }
}
