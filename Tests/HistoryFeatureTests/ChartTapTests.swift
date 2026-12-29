import ConcurrencyExtras
import Foundation
import SwiftUI
import Testing
@testable import AllWeatherChart
@testable import HistoryFeature

// A plot 200 points wide from 10 points into its chart, over the day from midnight on December 19, 2026, UTC.
// That a finger's tap reaches it, and leaves the drags, the scrolling and the callout's buttons alone,
// SmokeTests proves.
@MainActor
@Suite struct ChartTapTests {
    @Test("A tap selects the time under it, then lifts, so the moment is held")
    func aTapSelectsAndHolds() {
        let midnight = Date(timeIntervalSince1970: 1_797_638_400)
        let selected = LockIsolated<[Date?]>([])
        let expected: [Date?] = [midnight + 6 * 3_600, nil]

        let sut = ChartTap(
            plot: CGRect(x: 10, y: 5, width: 200, height: 100), domain: midnight ... midnight + 86_400,
            selection: Binding { nil } set: { date in selected.withValue { $0.append(date) } }
        )
        sut.select(at: CGPoint(x: 60, y: 50))

        #expect(selected.value == expected)
    }

    @Test("A tap beside, over or under the plot selects nothing", arguments: [
        CGPoint(x: 5, y: 50), CGPoint(x: 215, y: 50), CGPoint(x: 60, y: 2), CGPoint(x: 60, y: 110)
    ])
    func aTapOutsideThePlotSelectsNothing(point: CGPoint) {
        let midnight = Date(timeIntervalSince1970: 1_797_638_400)
        let selected = LockIsolated<[Date?]>([])

        let sut = ChartTap(
            plot: CGRect(x: 10, y: 5, width: 200, height: 100), domain: midnight ... midnight + 86_400,
            selection: Binding { nil } set: { date in selected.withValue { $0.append(date) } }
        )
        sut.select(at: point)

        #expect(selected.value.isEmpty)
    }

    @Test func aTapBeforeThePlotIsLaidOutSelectsNothing() {
        let midnight = Date(timeIntervalSince1970: 1_797_638_400)
        let selected = LockIsolated<[Date?]>([])

        let sut = ChartTap(
            plot: nil, domain: midnight ... midnight + 86_400, selection: Binding { nil } set: { date in selected.withValue { $0.append(date) } }
        )
        sut.select(at: CGPoint(x: 60, y: 50))

        #expect(selected.value.isEmpty)
    }
}
