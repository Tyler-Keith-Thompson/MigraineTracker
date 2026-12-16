// Property tests against a naive reference: whatever the pressure, the digits are its hundredths of
// an inch of mercury, or its whole hectopascals, rounded half away from zero.

import Foundation
import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing
@testable import PressureUnits

@Suite("PressureFormatStyle: properties", .timeLimit(.minutes(1)))
struct PressureFormatStylePropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds`
    // for `Gen<UInt64>.always(<seed>)` (not `.fixedSeed`, which replays swift-property-based's own
    // generator and changes between its releases). Draws are append-only: a new field draws last.
    @Test("Inches of mercury are the pressure's hundredths of an inch, rounded", .tags(.randomized))
    func inchesOfMercuryAreTheRoundedHundredths() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 500, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let kilopascals = generator.uniform(in: 0 ..< 200)
            let pressure = Measurement(value: kilopascals, unit: UnitPressure.kilopascals)
            // One inch of mercury is 3386.39 pascals in Foundation's table.
            let hundredths = Int((kilopascals * 1_000 / 3_386.39 * 100).rounded(.toNearestOrAwayFromZero))
            let fraction = String(hundredths % 100)
            let expected = "\(hundredths / 100).\(String(repeating: "0", count: 2 - fraction.count))\(fraction)"
            let expectedSpoken: String = "\(expected) inches of mercury"

            let actual = pressure.formatted(.pressure(in: .inchesOfMercury).locale(Locale(identifier: "en_US")))

            #expect(actual.digits == expected, "seed \(seed)")
            #expect(actual.spoken == expectedSpoken, "seed \(seed)")
        }
    }

    @Test("Hectopascals are the pressure's whole hectopascals, rounded", .tags(.randomized))
    func hectopascalsAreTheRoundedWholeNumber() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 500, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let kilopascals = generator.uniform(in: 0 ..< 200)
            let pressure = Measurement(value: kilopascals, unit: UnitPressure.kilopascals)
            let expected = String(Int((kilopascals * 10).rounded(.toNearestOrAwayFromZero)))

            let actual = pressure.formatted(.pressure(in: .hectopascals).locale(Locale(identifier: "en_US")))

            #expect(actual.digits == expected, "seed \(seed)")
        }
    }
}
