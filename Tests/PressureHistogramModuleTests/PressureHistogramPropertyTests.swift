// Property tests: any set of readings gives the histogram a naive reference gives. Each test is
// self-contained; see PressureHistogramTests.swift for hand-worked cases.

import BarometerService
import Foundation
import Generators
import MigraineTrackerTestSupport
import PressureUnits
import PropertyBased
import Sampling
import Testing
@testable import PressureHistogramModule

@Suite("PressureHistogramModule: properties", .timeLimit(.minutes(1)))
struct PressureHistogramPropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds`
    // for `Gen<UInt64>.always(<seed>)`. Draws are append-only: a new field draws last.
    // Timestamps fall on 20-second steps over three hours, so readings share minutes, hours and
    // moments, and sit on the stretches' edges. Pressures fall on hundredths of a hectopascal or
    // thousandths of an inch of mercury, so they round half away from zero and land on buckets'
    // bounds; a few are damaged.
    @Test("Any readings give the histogram a naive reference gives", .tags(.randomized))
    func anyReadingsMatchTheReference() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 300, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let readings = (0 ..< generator.integer(in: 0 ... 60)).map { _ in
                let timestamp = midnight.addingTimeInterval(Double(generator.integer(in: 0 ... 540)) * 20)
                let source: PressureSource = generator.bernoulli(0.5) ? .weather : .barometer
                let pressure = if generator.bernoulli(0.05) {
                    Measurement(value: [Double.nan, 0, -1, 2_000, .infinity][generator.integer(in: 0 ... 4)], unit: UnitPressure.hectopascals)
                } else if generator.bernoulli(0.5) {
                    Measurement(value: Double(generator.integer(in: 100_000 ... 100_800)) / 100, unit: UnitPressure.hectopascals)
                } else {
                    Measurement(value: Double(generator.integer(in: 29_500 ... 30_300)) / 1_000, unit: UnitPressure.inchesOfMercury)
                }
                return PressureReading(pressure: pressure, timestamp: timestamp, source: source)
            }
            let source: PressureSource = generator.bernoulli(0.5) ? .weather : .barometer
            let unit: PressureUnit = generator.bernoulli(0.5) ? .hectopascals : .inchesOfMercury
            let expected = ReferenceHistogram(readings: readings, source: source, unit: unit)

            let sut = PressureHistogram(readings: readings, source: source, unit: unit)

            #expect(sut.buckets.map(\.lowerBound.value) == expected.lowerBounds, "seed \(seed)")
            #expect(sut.buckets.map(\.upperBound.value) == expected.upperBounds, "seed \(seed)")
            #expect(sut.buckets.map(\.count) == expected.counts, "seed \(seed)")
            #expect(sut.buckets.allSatisfy { $0.lowerBound.unit == unit.dimension }, "seed \(seed)")
            #expect(sut.pressureRange?.lowerBound.value == expected.lowest, "seed \(seed)")
            #expect(sut.pressureRange?.upperBound.value == expected.highest, "seed \(seed)")
            #expect(sut.mostCommon?.lowerBound.value == expected.mostCommonLowerBound, "seed \(seed)")
        }
    }
}

/// The histogram worked out the slow, obvious way: readings sorted, a scan keeping the first of each
/// stretch, and the buckets found by dividing decimals.
private struct ReferenceHistogram {
    var lowerBounds: [Double] = []
    var upperBounds: [Double] = []
    var counts: [Int] = []
    var lowest: Double?
    var highest: Double?
    var mostCommonLowerBound: Double?

    init(readings: [PressureReading], source: PressureSource, unit: PressureUnit) {
        let spacing: Double = source == .weather ? 3_600 : 60
        let width: Decimal = unit == .hectopascals ? 1 : Decimal(string: "0.03")!
        let sorted = readings
            .filter { reading in
                let hectopascals = reading.pressure.converted(to: .hectopascals).value
                return reading.source == source && hectopascals > 0 && hectopascals < 2_000
            }
            .sorted { first, second in
                if first.timestamp != second.timestamp {
                    return first.timestamp < second.timestamp
                }
                return first.pressure.converted(to: .hectopascals).value < second.pressure.converted(to: .hectopascals).value
            }
        var seenStretches: Set<Double> = []
        var pressures: [Decimal] = []
        for reading in sorted {
            let stretch = (reading.timestamp.timeIntervalSinceReferenceDate / spacing).rounded(.down)
            guard !seenStretches.contains(stretch) else { continue }
            seenStretches.insert(stretch)
            pressures.append(Decimal(string: unit.rounded(reading.pressure).value.description)!)
        }
        guard let low = pressures.min(), let high = pressures.max() else { return }
        lowest = Self.double(low)
        highest = Self.double(high)
        var bucket = Self.roundedDown(low / width) * width
        while bucket <= high {
            let next = bucket + width
            let count = pressures.filter { $0 >= bucket && $0 < next }.count
            lowerBounds.append(Self.double(bucket))
            upperBounds.append(Self.double(next))
            counts.append(count)
            bucket = next
        }
        // The first of the highest counts: the lowest pressure of those tied.
        if let highestCount = counts.max(), let index = counts.firstIndex(of: highestCount) {
            mostCommonLowerBound = lowerBounds[index]
        }
    }

    private static func roundedDown(_ value: Decimal) -> Decimal {
        var value = value
        var result = Decimal()
        NSDecimalRound(&result, &value, 0, .down)
        return result
    }

    private static func double(_ value: Decimal) -> Double {
        Double(value.description)!
    }
}
