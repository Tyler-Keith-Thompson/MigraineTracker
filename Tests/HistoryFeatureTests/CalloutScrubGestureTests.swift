import ConcurrencyExtras
import Foundation
import SwiftUI
import Testing
import UIKit
@testable import AllWeatherChart
@testable import HistoryFeature

// A plot 200 points wide from 10 points into its chart, over the day from midnight on December 19, 2026, UTC.
// That a finger on the callout's buttons reaches the gesture, SmokeTests proves: SwiftUI hands a recognizer
// touches from a real finger alone.
@MainActor
@Suite struct CalloutScrubGestureTests {
    @Test("A drag selects the time under the finger as it goes, and nothing more once it lifts or is cut short", arguments: [
        UIGestureRecognizer.State.ended, .cancelled
    ])
    func aDragMovesTheSelection(end: UIGestureRecognizer.State) {
        let midnight = Date(timeIntervalSince1970: 1_797_638_400)
        let selected = LockIsolated<[Date?]>([])
        let expected: [Date?] = [midnight + 6 * 3_600, midnight + 12 * 3_600, midnight + 24 * 3_600, nil]

        let sut = CalloutScrubGesture(
            plot: CGRect(x: 10, y: 5, width: 200, height: 100), domain: midnight ... midnight + 86_400,
            selection: Binding { nil } set: { date in selected.withValue { $0.append(date) } }
        )
        sut.scrub(.possible, at: 60)
        sut.scrub(.began, at: 60)
        sut.scrub(.changed, at: 110)
        sut.scrub(.changed, at: 400)
        sut.scrub(end, at: 400)
        // A drag up or down, which never began.
        sut.scrub(.failed, at: 400)

        #expect(selected.value == expected)
    }

    @Test func aDragBeforeThePlotIsLaidOutSelectsNothing() {
        let midnight = Date(timeIntervalSince1970: 1_797_638_400)
        let selected = LockIsolated<[Date?]>([])

        let sut = CalloutScrubGesture(
            plot: nil, domain: midnight ... midnight + 86_400, selection: Binding { nil } set: { date in selected.withValue { $0.append(date) } }
        )
        sut.scrub(.began, at: 60)

        #expect(selected.value.isEmpty)
    }

    @Test(
        "Only a drag that starts out sideways scrubs, so one up or down scrolls the screen",
        arguments: [(300.0, 20.0, true), (-300, 20, true), (20, 300, false), (20, -300, false), (100, 100, false), (0, 0, false)]
    )
    func onlyASidewaysDragScrubs(across: Double, down: Double, expected: Bool) {
        let actual = SidewaysPanGestureRecognizer.isSideways(CGPoint(x: across, y: down))

        #expect(actual == expected)
    }
}
