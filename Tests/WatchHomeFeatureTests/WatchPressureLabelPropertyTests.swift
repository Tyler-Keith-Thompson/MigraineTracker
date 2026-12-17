// A property test against a naive reference: for any report and any age, the figure is the report's
// pressure written in its unit, and the caption gives the time while the report is three hours old
// or less and how long ago it was after that.

import BarometerService
import Foundation
import Generators
import MigraineTrackerTestSupport
import PressureUnits
import PropertyBased
import Sampling
import Testing
import WatchTransfer
@testable import WatchHomeFeature

@Suite("WatchHomeFeature: properties")
struct WatchPressureLabelPropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds`
    // for `Gen<UInt64>.always(<seed>)`. Draws are append-only: a new field draws last. Ages fall
    // around the three hours half the time, so the edge is tried often.
    @Test("Any report shows its pressure in its unit, and its time until it is three hours old", .tags(.randomized))
    func anyReportShowsItsPressureAndItsTimeUntilItIsThreeHoursOld() async throws {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        let utc = try #require(TimeZone(identifier: "UTC"))
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let timestamp = Date(timeIntervalSince1970: 1_797_346_800 + generator.uniform(in: 0 ..< 86_400))
            let report = PressureReport(
                pressure: Measurement(value: generator.uniform(in: 950 ..< 1_060), unit: .hectopascals),
                timestamp: timestamp,
                threeHourChange: nil,
                unit: generator.bernoulli(0.5) ? .hectopascals : .inchesOfMercury
            )
            let age = generator.bernoulli(0.5)
                ? 3 * 3_600 + Double(generator.integer(in: -2 ... 2))
                : generator.uniform(in: 0 ..< 7 * 86_400)
            let locale = Locale(identifier: "en_US")
            let expectedFigure = report.pressure.formatted(.pressure(in: report.unit).locale(locale)).digits
            let expectedFresh = age <= 3 * 3_600

            let actual = WatchPressureLabel(
                .report(report, barometer: nil, now: timestamp.addingTimeInterval(age)),
                locale: locale,
                calendar: Calendar(identifier: .gregorian),
                timeZone: utc
            )

            #expect(actual.figure == expectedFigure, "seed \(seed)")
            #expect(actual.caption.hasPrefix("Sea level at ") == expectedFresh, "seed \(seed)")
            #expect(actual.caption.hasSuffix(" ago") == !expectedFresh, "seed \(seed)")
        }
    }
}
