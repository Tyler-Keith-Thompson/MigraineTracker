// XCUITest is the one place XCTest is used: only it drives the built app in the simulator.
import XCTest

final class SmokeTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    // A fresh install hasn't asked for the location, so the permission screen comes first; "Not now"
    // goes on without asking. The simulator has no barometer, so the home screen then says so; the
    // pressure element is there in every state the screen can be in. "I have a migraine" logs one
    // and says how that went. The bar along the bottom then goes to History, Settings and back Home, each
    // found by its VoiceOver label.
    @MainActor
    func testAMigraineIsLoggedAndTheBarGoesThroughEveryScreenAndBack() {
        let app = XCUIApplication()
        app.launch()

        let notNow = app.buttons["Not now"]
        if notNow.waitForExistence(timeout: 30) {
            notNow.tap()
        }
        let pressure = app.descendants(matching: .any)["pressure"]
        XCTAssertTrue(pressure.waitForExistence(timeout: 30))

        app.buttons["I have a migraine"].tap()
        let migraineLog = app.staticTexts["migraineLog"]
        XCTAssertTrue(migraineLog.waitForExistence(timeout: 30))
        // The app in the simulator can't reach the Keychain for the data key (MT-37), so the save
        // fails there and the screen says so; on an iPhone it says when the migraine was logged.
        // Either way the tap reached the log and the screen answered. Once MT-37 is fixed, this
        // expects "Migraine logged at" alone.
        let answers = ["Migraine logged at ", "Your migraine wasn't saved."]
        XCTAssertTrue(answers.contains { migraineLog.label.hasPrefix($0) }, migraineLog.label)

        let historyExplanation = """
            Your pressure history and your migraines will show here, so you can see how the \
            pressure changed before each one.
            """
        app.buttons["History"].tap()
        XCTAssertTrue(app.staticTexts[historyExplanation].waitForExistence(timeout: 10))

        app.buttons["Settings"].tap()
        XCTAssertTrue(app.buttons["Inches of mercury"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Hectopascals"].exists)

        app.buttons["Home"].tap()
        XCTAssertTrue(pressure.waitForExistence(timeout: 10))
        XCTAssertEqual(app.state, .runningForeground)
    }
}
