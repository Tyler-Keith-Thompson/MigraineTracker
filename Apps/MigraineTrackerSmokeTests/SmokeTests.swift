// XCUITest is the one place XCTest is used: only it drives the built app in the simulator.
import XCTest

/// The units picked in Settings, each by its button's name, and how long to wait on Home before tapping.
private struct Round {
    let pressure: String
    let temperature: String
    let pause: TimeInterval
}

/// How the person came to History before sliding its row of charts.
private enum HistoryVisit: CaseIterable {
    case opened, backFromAnotherTab, scrolledDownAndUp
}

final class SmokeTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    // A fresh install hasn't been through the onboarding, so its first page comes first: Next
    // through the three that explain, then "Not now" for the location (the simulator has no
    // barometer, so there is no motion page; "Not now" on it too where there is), so nothing is asked
    // and the app goes on without either, then "Not now" on the sharing page, leaving usage analytics
    // off, and on each page after it. The home screen then waits for the weather; the pressure element
    // is there in every state the screen can be in. "I have a migraine" logs one, sealed
    // under the data key the Keychain keeps (the simulator build's entitlements let it), and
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
            // A page shows its title and Skip alone until the system has said what was answered
            // before, which a busy Mac makes slow.
            let notNow = app.buttons["Not now"]
            XCTAssertTrue(notNow.waitForExistence(timeout: 30), title)
            notNow.tap()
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

    // The units picked in Settings show on Home, and what is tapped there answers the first tap, however
    // soon it comes: "Log another kind of pain" and "I have a migraine", pinned over the bar, then the
    // bar's four tabs; then a tap on History's chart, and a drag from its
    // callout's button. The figure comes from the debug drawer's sample week, as the simulator has no
    // barometer and no location for the weather, and the drawer clears it at the end. The onboarding's
    // pages are passed as seen on the command line, which keeps nothing, so the test runs alone or
    // beside the other, in any order.
    @MainActor
    func testTheUnitsPickedShowOnHomeAndItsButtonsAnswerTheFirstTap() {
        let app = XCUIApplication()
        let pages = "weather,pressure,headfront,motion,location,sharing,notifications,health,medications,calendar,sync,mainKind"
        app.launchArguments = ["-onboardingPagesSeen", "(\(pages))"]
        app.launch()
        let pressure = app.descendants(matching: .any)["pressure"]
        XCTAssertTrue(pressure.waitForExistence(timeout: 30))
        // Control-D opens the drawer, where the week is seeded. A key typed as the app has just launched
        // can be lost on a busy Mac, so it is typed again while no drawer has come.
        let filter = app.textFields["Filter plugins and actions"]
        for _ in 0 ..< 3 where !filter.exists {
            app.typeKey("d", modifierFlags: .control)
            _ = filter.waitForExistence(timeout: 10)
        }
        XCTAssertTrue(filter.exists)
        filter.tap()
        filter.typeText("Sample Data\n")
        // The iPhone's drawer lists the plugins, each opened by a tap; the iPad's shows each one open.
        let seed = app.buttons["Seed a Week…, asks before adding sample pressure and migraines"]
        if !seed.waitForExistence(timeout: 3) {
            app.buttons["Sample Data"].tap()
        }
        // Refused while the launch still looks for a data key from another device, so tried again.
        let seeded = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Status, Seeded'")).firstMatch
        for _ in 0 ..< 6 where !seeded.exists {
            seed.tap()
            app.buttons["Add Sample Week to the history and migraine log"].tap()
            _ = seeded.waitForExistence(timeout: 5)
        }
        XCTAssertTrue(seeded.exists)
        // The first match dims the whole screen beside the drawer; the last is the drawer's own ×.
        let closeDrawer = app.buttons.matching(identifier: "Close the debug drawer")
        closeDrawer.element(boundBy: closeDrawer.count - 1).tap()
        XCTAssertTrue(closeDrawer.firstMatch.waitForNonExistence(timeout: 5))

        // Each unit twice, with no pause the first time and a second the next, ending on the units a
        // fresh install in the US starts with.
        let rounds = [
            Round(pressure: "Hectopascals", temperature: "Celsius", pause: 0),
            Round(pressure: "Inches of mercury", temperature: "Fahrenheit", pause: 0),
            Round(pressure: "Hectopascals", temperature: "Celsius", pause: 1),
            Round(pressure: "Inches of mercury", temperature: "Fahrenheit", pause: 1)
        ]
        for round in rounds {
            app.buttons["Settings"].tap()
            app.buttons["settingsUnits"].tap()
            app.buttons[round.temperature].tap()
            XCTAssertTrue(app.staticTexts["Every temperature now shows in degrees \(round.temperature)."].waitForExistence(timeout: 5))
            app.buttons[round.pressure].tap()
            XCTAssertTrue(app.staticTexts["Every pressure now shows in \(round.pressure.lowercased())."].waitForExistence(timeout: 5))

            app.buttons["Home"].tap()
            Thread.sleep(forTimeInterval: round.pause)
            app.buttons["Log another kind of pain"].tap()
            XCTAssertTrue(app.staticTexts["What kind of pain?"].waitForExistence(timeout: 5))
            app.buttons["I have a migraine"].tap()
            let undo = app.buttons["Undo the migraine just logged"]
            XCTAssertTrue(undo.waitForExistence(timeout: 5))
            undo.tap()
            XCTAssertTrue(app.staticTexts["Migraine removed"].waitForExistence(timeout: 10))
            XCTAssertTrue(pressure.label.hasPrefix("Air pressure ") && pressure.label.contains(round.pressure.lowercased()), pressure.label)

            for tab in ["History", "Insights", "Settings", "Home"] {
                app.buttons[tab].tap()
                XCTAssertTrue(app.buttons[tab].wait(for: \.isSelected, toEqual: true, timeout: 5), tab)
            }
        }

        // On History, a finger that starts on the held moment's "Add a migraine here" and goes sideways
        // scrubs the chart, as one on the chart does, and adds nothing.
        app.buttons["History"].tap()
        let chart = app.descendants(matching: .any)["weatherTimeline"]
        XCTAssertTrue(chart.waitForExistence(timeout: 10))
        chart.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.3))
            .press(forDuration: 0.1, thenDragTo: chart.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.3)))
        let add = app.buttons["addMigraine"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        // A tap elsewhere on the chart moves the held moment there, and leaves it held.
        let dragged = chart.value as? String
        chart.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.6)).tap()
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        XCTAssertNotEqual(chart.value as? String, dragged)
        let held = chart.value as? String
        add.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: add.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)))
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        XCTAssertNotEqual(chart.value as? String, held)
        XCTAssertFalse(app.buttons["changeAddedMigraineTime"].exists)

        app.typeKey("d", modifierFlags: .control)
        let clear = app.buttons["Clear History and Migraines…, asks before deleting"]
        // The drawer opens on the page it was closed on, or on its list.
        if !clear.waitForExistence(timeout: 5) {
            app.buttons["Sample Data"].tap()
        }
        clear.tap()
        app.buttons["Delete All pressure readings and migraines"].tap()
        XCTAssertTrue(clear.waitForExistence(timeout: 10))
    }

    // At a larger text size History's row of charts is wider than an iPhone, and slides sideways to its
    // last chart, whose chip then answers a tap: on a History just opened, on one come back to from
    // another tab, and after the screen was scrolled down and up again. "All", the last period, is on the
    // screen each time, and at an accessibility text size, where the periods are a row of chips too, slides
    // into it. The week comes from the debug drawer, so the screen holds its charts and log; the drawer
    // clears it at the end. The launch arguments pass the onboarding, turn on the chart of all the weather,
    // which puts one more chip in the row, and set the text size; nothing keeps them.
    @MainActor
    func testHistorysRowOfChartsSlidesToItsLastAtLargerTextSizes() {
        let app = XCUIApplication()
        let pages = "weather,pressure,headfront,motion,location,sharing,notifications,health,medications,calendar,sync,mainKind"
        let arguments = ["-onboardingPagesSeen", "(\(pages))", "-optionalFeature.allWeatherChart", "YES"]
        app.launchArguments = arguments
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["pressure"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.seedSampleWeek())

        let all = app.buttons["All"]
        let charts = app.buttons.matching(identifier: "historySeries")
        let first = charts["All weather"]
        let last = charts["Air"]
        // The largest size with a segmented control for the periods, which can't slide, and the smallest with chips.
        for (size, periodsSlide) in [("UICTContentSizeCategoryXXXL", false), ("UICTContentSizeCategoryAccessibilityM", true)] {
            app.terminate()
            app.launchArguments = arguments + ["-UIPreferredContentSizeCategoryName", size]
            app.launch()
            XCTAssertTrue(app.buttons["History"].waitForExistence(timeout: 30))
            app.buttons["History"].tap()
            let window = app.windows.firstMatch.frame
            XCTAssertTrue(all.waitForExistence(timeout: 10), size)
            let top = all.frame.minY
            for visit in HistoryVisit.allCases {
                let step = "\(size), \(visit)"
                switch visit {
                case .opened:
                    break
                case .backFromAnotherTab:
                    app.buttons["Settings"].tap()
                    XCTAssertTrue(app.buttons["settingsUnits"].waitForExistence(timeout: 10), step)
                    app.buttons["History"].tap()
                case .scrolledDownAndUp:
                    app.swipeUp()
                    // An iPad can hold the whole screen, down to its last button, which then has nowhere to scroll.
                    let bottom = app.buttons["addPastMigraine"]
                    XCTAssertTrue(all.frame.minY < top || (window.contains(bottom.frame) && bottom.isHittable), "\(step): \(bottom.frame)")
                    app.scrollUp(until: all, isAt: top)
                    // The row stays where it was slid to, so it goes back to its start first.
                    app.slideRow(until: first, isIn: window)
                    first.tap()
                }
                XCTAssertTrue(first.wait(for: \.isSelected, toEqual: true, timeout: 10), step)
                // An iPad holds the whole row, which then has nowhere to slide.
                XCTAssertTrue(window.width > 500 || !window.contains(last.frame), "\(step): \(last.frame) in \(window)")

                app.slideRow(until: last, isIn: window)

                XCTAssertTrue(window.contains(last.frame) && last.isHittable, "\(step): \(last.frame) in \(window)")
                last.tap()
                XCTAssertTrue(last.wait(for: \.isSelected, toEqual: true, timeout: 5), step)
                XCTAssertTrue(app.staticTexts["Air quality"].waitForExistence(timeout: 5), step)
                if periodsSlide {
                    app.slideRow(until: all, isIn: window)
                }
                XCTAssertTrue(window.contains(all.frame) && all.isHittable, "\(step): \(all.frame) in \(window)")
            }
        }

        // At the size a fresh install has, as the week was seeded.
        app.terminate()
        app.launchArguments = arguments
        app.launch()
        XCTAssertTrue(app.buttons["History"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.clearSampleWeek())
    }
}

// What a finger does, apart from the test that says what should come of it.
@MainActor
extension XCUIApplication {
    /// Slides the row `button` is in sideways, until the whole button is in `window` or six slides haven't
    /// brought it there.
    fileprivate func slideRow(until button: XCUIElement, isIn window: CGRect) {
        for _ in 0 ..< 6 where !window.contains(button.frame) {
            let row = coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 0, dy: button.frame.midY))
            let leading = row.withOffset(CGVector(dx: window.width * 0.2, dy: 0))
            let trailing = row.withOffset(CGVector(dx: window.width * 0.9, dy: 0))
            let isPastTheTrailingEdge = button.frame.maxX > window.maxX
            (isPastTheTrailingEdge ? trailing : leading)
                .press(forDuration: 0.05, thenDragTo: isPastTheTrailingEdge ? leading : trailing)
        }
    }

    /// Scrolls the screen up until `button`'s top is back at `top`, or six swipes haven't brought it there.
    fileprivate func scrollUp(until button: XCUIElement, isAt top: CGFloat) {
        for _ in 0 ..< 6 where button.frame.minY < top {
            swipeDown()
        }
    }

    /// Opens the debug drawer on its Sample Data page. The test above says what each step is for.
    private func openSampleData() {
        let filter = textFields["Filter plugins and actions"]
        for _ in 0 ..< 3 where !filter.exists {
            typeKey("d", modifierFlags: .control)
            _ = filter.waitForExistence(timeout: 10)
        }
        filter.tap()
        filter.typeText("Sample Data\n")
        if !buttons["Seed a Week…, asks before adding sample pressure and migraines"].waitForExistence(timeout: 3) {
            buttons["Sample Data"].tap()
        }
    }

    /// Seeds the debug drawer's sample week, leaving the drawer open; whether it was seeded.
    fileprivate func seedSampleWeek() -> Bool {
        openSampleData()
        let seeded = staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Status, Seeded'")).firstMatch
        for _ in 0 ..< 6 where !seeded.exists {
            buttons["Seed a Week…, asks before adding sample pressure and migraines"].tap()
            buttons["Add Sample Week to the history and migraine log"].tap()
            _ = seeded.waitForExistence(timeout: 5)
        }
        return seeded.exists
    }

    /// Deletes what the sample week added; whether the drawer is back on its page after.
    fileprivate func clearSampleWeek() -> Bool {
        openSampleData()
        let clear = buttons["Clear History and Migraines…, asks before deleting"]
        clear.tap()
        buttons["Delete All pressure readings and migraines"].tap()
        return clear.waitForExistence(timeout: 10)
    }
}
