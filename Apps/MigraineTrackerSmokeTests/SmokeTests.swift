// XCUITest is the one place XCTest is used: only it drives the built app in the simulator.
import XCTest

final class SmokeTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    // A fresh install hasn't asked for the location, so the permission screen comes first; "Not now"
    // goes on without asking. The simulator has no barometer, so the home screen then says so; the
    // pressure element is there in every state the screen can be in.
    @MainActor
    func testTheHomeScreenShowsThePressure() {
        let app = XCUIApplication()
        app.launch()

        let notNow = app.buttons["Not now"]
        if notNow.waitForExistence(timeout: 30) {
            notNow.tap()
        }
        let pressure = app.descendants(matching: .any)["pressure"]
        XCTAssertTrue(pressure.waitForExistence(timeout: 30))
        XCTAssertEqual(app.state, .runningForeground)
    }
}
