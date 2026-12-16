// Property tests against a naive reference: whatever the change, the digits are its signed tenths
// of a hectopascal, rounded half away from zero.

import Foundation
import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing
@testable import PressureUnits

@Suite("PressureChangeFormatStyle: properties", .timeLimit(.minutes(1)))
struct PressureChangeFormatStylePropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds`
    // for `Gen<UInt64>.always(<seed>)`. Draws are append-only: a new field draws last. Changes are
    // whole hundredths of a hectopascal, so the reference's arithmetic on them is exact enough to
    // round as the decimal reads.
    @Test("A change in hectopascals is its signed tenths, rounded", .tags(.randomized))
    func hectopascalsAreTheSignedRoundedTenths() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 500, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let hundredths = generator.integer(in: -2_000 ... 2_000)
            let change = Measurement(value: Double(hundredths) / 100, unit: UnitPressure.hectopascals)
            // Half away from zero, in whole numbers: a hundredth ending in 5 rounds outward.
            let tenths = (abs(hundredths) + 5) / 10 * (hundredths < 0 ? -1 : 1)
            let sign = tenths > 0 ? "+" : tenths < 0 ? "-" : ""
            let expected = "\(sign)\(abs(tenths) / 10).\(abs(tenths) % 10)"

            let actual = change.formatted(.pressureChange(in: .hectopascals).locale(Locale(identifier: "en_US")))

            #expect(actual.digits == expected, "seed \(seed)")
        }
    }
}
