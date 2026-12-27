// XCUITest is the one place XCTest is used: only it drives the built app in the simulator.
import XCTest

/// A phrase, the shortcut it brings up in Spotlight, the answer, and the button that puts the answer away.
private struct Request {
    let phrase: String
    let shortcut: String
    let symbol: String
    let answer: String
    let dismissal: String
}

final class SpotlightTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    // An answer stays over every screen until it is dismissed, so one a failure left behind would
    // pass for the next run's.
    override func tearDown() async throws {
        await MainActor.run {
            let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            for name in ["Cancel", "Done"] where system.buttons[name].exists {
                system.buttons[name].tap()
            }
        }
    }

    // The phrases a person says to Siri, typed into Spotlight, which finds the same App Shortcuts and runs
    // the same intents, and shows on screen the words Siri would say. Siri itself can't be asked here:
    // XCUIDevice's `siriService` presents it, but the iPhone simulator has none of the language models Siri
    // matches an app's phrases with, so it answers every one of them from the web.
    //
    // A fresh install says what it is waiting for, then logs a headache. The same phrase again asks first,
    // and Cancel leaves the one entry in the app's log, at the time that was said.
    @MainActor
    func testThePhrasesForSiriAreAnsweredInTheAppsWordsAndLogOneHeadache() throws {
        let app = XCUIApplication()
        let pages = "weather,pressure,headfront,motion,location,sharing,notifications,health,medications,calendar,sync,mainKind"
        app.launchArguments = ["-onboardingPagesSeen", "(\(pages))"]
        // The phrases reach the system once the app has been opened.
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["pressure"].waitForExistence(timeout: 30))
        let history = app.buttons["History"]
        let historyFrame = history.frame

        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let spotlight = XCUIApplication(bundleIdentifier: "com.apple.Spotlight")
        // In an answer, * and ? stand for any text and any one character. The symbol tells the "Headache"
        // that logs one now from the "Headache" that asks when it started.
        let requests = [
            Request(
                phrase: "What's my migraine risk in Headfront", shortcut: "Migraine Risk", symbol: "exclamationmark.triangle",
                answer: "Log your first migraine and Headfront will start estimating your risk.", dismissal: "Done"
            ),
            Request(
                phrase: "What's the pressure in Headfront", shortcut: "Air Pressure", symbol: "gauge",
                answer: "Headfront has no pressure reading from the last day yet. "
                    + "It doesn't know where you are yet, so it can't get the weather.", dismissal: "Done"
            ),
            Request(
                phrase: "Log a headache in Headfront", shortcut: "Headache", symbol: "plus.circle",
                answer: "Logged a headache at *. You can delete it in Headfront's History.", dismissal: "Done"
            ),
            Request(
                phrase: "Log a headache in Headfront", shortcut: "Headache", symbol: "plus.circle",
                answer: "You may have logged this already. Log another?", dismissal: "Cancel"
            )
        ]
        var answers: [String] = []
        XCUIDevice.shared.press(.home)
        for request in requests {
            // Before it is in front, Spotlight may not be running, or be suspended, and answers no query, so
            // its state comes first. A swipe that comes while the home screen is still arriving opens nothing.
            let field = spotlight.descendants(matching: .any)["SpotlightSearchField"]
            for _ in 0 ..< 5 where spotlight.state != .runningForeground || !field.exists {
                system.swipeDown()
                if spotlight.wait(for: .runningForeground, timeout: 5) {
                    _ = field.waitForExistence(timeout: 5)
                }
            }
            XCTAssertTrue(spotlight.keyboards.firstMatch.waitForExistence(timeout: 30))
            field.typeText(request.phrase)

            // By the words in the row, as a shortcut run before can become the Top Hit, whose label differs.
            let result = spotlight.cells.containing(.staticText, identifier: request.shortcut)
                .containing(.image, identifier: request.symbol).firstMatch
            // The system lists a new app's shortcuts in its own time, minutes on a simulator just made, and
            // Spotlight searches only when the words change, so type the last letter again until it is there.
            let deadline = Date(timeIntervalSinceNow: 480)
            while !result.waitForExistence(timeout: 5), Date.now < deadline {
                field.typeText(XCUIKeyboardKey.delete.rawValue + request.phrase.suffix(1))
            }
            XCTAssertTrue(result.exists, "\(request.phrase): \(spotlight.debugDescription)")
            // Results from the web arrive after the app's and push them down, so tap once the row has held
            // still for a second; it has no frame while it is being laid out. The tap scrolls to a row under
            // the keyboard itself, and Spotlight gives a row's frame as it was before any scrolling.
            var frame = CGRect.null
            for _ in 0 ..< 20 where frame.isEmpty || frame != result.frame {
                frame = result.frame
                _ = result.waitForNonExistence(timeout: 1)
            }
            result.tap()

            let answer = system.staticTexts.matching(NSPredicate(format: "label LIKE %@", request.answer)).firstMatch
            XCTAssertTrue(answer.waitForExistence(timeout: 30), "\(request.phrase): \(system.debugDescription)")
            answers.append(answer.label)
            let dismissal = system.buttons[request.dismissal]
            dismissal.tap()
            XCTAssertTrue(dismissal.waitForNonExistence(timeout: 10))
            // Home closes the search, whose field stays a moment longer.
            XCUIDevice.shared.press(.home)
            XCTAssertTrue(field.waitForNonExistence(timeout: 10))
        }

        // The app zooms open, and a tap aimed on the way lands elsewhere, so wait for the tab to be in place.
        app.activate()
        XCTAssertTrue(history.wait(for: \.frame, toEqual: historyFrame, timeout: 10))
        history.tap()
        let logRow = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Your log'")).firstMatch
        for _ in 0 ..< 8 where !logRow.isHittable {
            app.swipeUp()
        }
        logRow.tap()
        let time = try XCTUnwrap(answers[2].firstMatch(of: #/at (.+?)\. /#)?.1)
        let entry = app.staticTexts.matching(NSPredicate(format: "label LIKE %@", "Headache, *\(time)")).firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertEqual(app.buttons.matching(identifier: "deleteMigraine").count, 1)
    }
}
