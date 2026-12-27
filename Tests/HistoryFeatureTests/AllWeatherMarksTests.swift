import Foundation
@testable import PressureTimelineModule
import SwiftUI
import Testing
@testable import HistoryFeature

// The plots span 3:30 PM to 9:30 PM UTC on December 15, 2026, as over a history whose first entry was
// logged at 3:30 PM; the moments are an hour long, from the hour.
@MainActor
@Suite struct AllWeatherMarksTests {
    // The moment holding the first entry starts at 3:00 PM, before the plots do.
    @Test(arguments: [
        (start: -1_800.0, expected: 0.0),
        (start: 0.0, expected: 0.0),
        (start: 1_800.0, expected: 1_800.0),
        (start: 21_600.0, expected: 21_600.0)
    ]) func aMomentsLineStandsAtItsStartOrThePlotsStartWhenThatIsLater(start: Double, expected: Double) {
        let halfPastThree = Date(timeIntervalSince1970: 1_797_348_600)
        let moment = PressureMoment(
            interval: DateInterval(start: halfPastThree + start, duration: 3_600), readings: [], conditions: [], migraines: [], isGapEdge: false
        )

        let sut = AllWeatherMarks(
            plots: CGRect(x: 0, y: 0, width: 300, height: 400),
            words: [],
            domain: halfPastThree ... halfPastThree + 21_600,
            forecastStart: nil,
            marks: PainMarks(entries: [], isShown: true, filter: .all, logHoldsOtherKinds: false),
            selected: moment
        )

        #expect(sut.ruleTime == halfPastThree + expected)
    }

    @Test func aMomentPastThePlotsEndHasNoLine() {
        let halfPastThree = Date(timeIntervalSince1970: 1_797_348_600)
        let moment = PressureMoment(
            interval: DateInterval(start: halfPastThree + 21_601, duration: 3_600), readings: [], conditions: [], migraines: [], isGapEdge: false
        )

        let sut = AllWeatherMarks(
            plots: CGRect(x: 0, y: 0, width: 300, height: 400),
            words: [],
            domain: halfPastThree ... halfPastThree + 21_600,
            forecastStart: nil,
            marks: PainMarks(entries: [], isShown: true, filter: .all, logHoldsOtherKinds: false),
            selected: moment
        )

        #expect(sut.ruleTime == nil)
    }
}
