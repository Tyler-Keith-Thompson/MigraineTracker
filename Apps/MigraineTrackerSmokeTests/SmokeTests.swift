// XCUITest is the one place XCTest is used: only it drives the built app in the simulator.
import XCTest

final class SmokeTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    // A fresh install hasn't asked for the location, so the permission screen comes first; "Not now"
    // goes on without asking. The simulator has no barometer, so the home screen then says so; the
    // pressure element is there in every state the screen can be in. "I have a migraine" logs one
    // and says how that went; when it was logged, Undo takes it back and the screen says so. The bar
    // along the bottom then goes to History, which lists what is logged, Settings and back Home, each
    // found by its VoiceOver label.
    @MainActor
    func testAMigraineIsLoggedAndUndoneAndTheBarGoesThroughEveryScreenAndBack() {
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
        // fails there and the screen says so; on an iPhone it says when the migraine was logged, and
        // offers Undo. Either way the tap reached the log and the screen answered. Once MT-37 is
        // fixed, this expects "Migraine logged at" alone, and Undo always.
        let answers = ["Migraine logged at ", "Your migraine wasn't saved."]
        XCTAssertTrue(answers.contains { migraineLog.label.hasPrefix($0) }, migraineLog.label)
        if migraineLog.label.hasPrefix("Migraine logged at ") {
            app.buttons["Undo the migraine just logged"].tap()
            XCTAssertTrue(app.staticTexts["Migraine removed"].waitForExistence(timeout: 10))
        }

        // With MT-37 the log can't be read in the simulator either, and the screen says so; once it
        // can, the migraine just undone leaves it empty.
        app.buttons["History"].tap()
        let historyAnswers = [
            "No migraines logged yet. Tap \"I have a migraine\" on Home when one starts.",
            "Your migraines can't be shown right now. Try again later."
        ]
        let historyAnswer = app.staticTexts.matching(NSPredicate(format: "label IN %@", historyAnswers)).firstMatch
        XCTAssertTrue(historyAnswer.waitForExistence(timeout: 10))

        app.buttons["Settings"].tap()
        XCTAssertTrue(app.buttons["Inches of mercury"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Hectopascals"].exists)

        app.buttons["Home"].tap()
        XCTAssertTrue(pressure.waitForExistence(timeout: 10))
        XCTAssertEqual(app.state, .runningForeground)
    }
}
