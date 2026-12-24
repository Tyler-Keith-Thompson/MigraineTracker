import BarometerService
import Foundation
import Generators
import MigraineTrackerTestSupport
import PressureUnits
import PropertyBased
import Sampling
import Testing
@testable import PressureHistogramModule

// The ranges the history's histogram draws a bar for: hand-worked cases, then a property against a
// naive reference that sums each range's buckets by their middles.
@Suite("PressureHistogramModule: the histogram's ranges", .timeLimit(.minutes(1)))
struct PressureHistogramRangesTests {
    @Test func twentyHectopascalsJoinInFourRangesOfFive() {
        let start = Date(timeIntervalSince1970: 1_797_379_200)
        let readings = (0 ..< 20).map { hour in
            PressureReading(
                pressure: Measurement(value: Double(1_000 + hour), unit: .hectopascals),
                timestamp: start.addingTimeInterval(Double(hour) * 3_600),
                source: .weather
            )
        }
        let histogram = PressureHistogram(readings: readings, source: .weather, unit: .hectopascals)
        let expectedLowerBounds: [Double] = [1_000, 1_005, 1_010, 1_015]
        let expectedUpperBounds: [Double] = [1_005, 1_010, 1_015, 1_020]
        let expectedCounts = [5, 5, 5, 5]

        let actual = histogram.ranges(atMost: 6)

        #expect(actual.map(\.lowerBound.value) == expectedLowerBounds)
        #expect(actual.map(\.upperBound.value) == expectedUpperBounds)
        #expect(actual.map(\.count) == expectedCounts)
    }

    @Test func inchesOfMercuryJoinTheirBucketsInPairsWhenElevenAreTooMany() {
        let start = Date(timeIntervalSince1970: 1_797_379_200)
        let readings = [29.80, 30.10].enumerated().map { hour, pressure in
            PressureReading(
                pressure: Measurement(value: pressure, unit: .inchesOfMercury),
                timestamp: start.addingTimeInterval(Double(hour) * 3_600),
                source: .weather
            )
        }
        let histogram = PressureHistogram(readings: readings, source: .weather, unit: .inchesOfMercury)
        let expectedHundredths: [Double] = [2_976, 2_982, 2_988, 2_994, 3_000, 3_006]
        let expectedCounts = [1, 0, 0, 0, 0, 1]

        let actual = histogram.ranges(atMost: 6)

        #expect(actual.map { ($0.lowerBound.value * 100).rounded() } == expectedHundredths)
        #expect(actual.map(\.count) == expectedCounts)
        #expect(actual.allSatisfy { $0.lowerBound.unit == UnitPressure.inchesOfMercury })
    }

    @Test func sixBucketsAtALimitOfSixStayAsTheyAre() {
        let start = Date(timeIntervalSince1970: 1_797_379_200)
        let readings = (0 ..< 6).map { hour in
            PressureReading(
                pressure: Measurement(value: Double(1_012 + hour), unit: .hectopascals),
                timestamp: start.addingTimeInterval(Double(hour) * 3_600),
                source: .weather
            )
        }
        let histogram = PressureHistogram(readings: readings, source: .weather, unit: .hectopascals)
        let expectedLowerBounds: [Double] = [1_012, 1_013, 1_014, 1_015, 1_016, 1_017]

        let actual = histogram.ranges(atMost: 6)

        #expect(actual.map(\.lowerBound.value) == expectedLowerBounds)
    }

    @Test func oneReadingIsOneRange() {
        let reading = PressureReading(
            pressure: Measurement(value: 1_013, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_379_200),
            source: .weather
        )
        let histogram = PressureHistogram(readings: [reading], source: .weather, unit: .hectopascals)
        let expected = [PressureRange(
            lowerBound: Measurement(value: 1_013, unit: .hectopascals),
            upperBound: Measurement(value: 1_014, unit: .hectopascals),
            count: 1
        )]

        let actual = histogram.ranges(atMost: 6)

        #expect(actual == expected)
    }

    @Test func aLimitOfZeroJoinsTheBucketsAsALimitOfOneDoes() {
        let start = Date(timeIntervalSince1970: 1_797_379_200)
        let readings = [1_012.0, 1_013.0].enumerated().map { hour, pressure in
            PressureReading(
                pressure: Measurement(value: pressure, unit: .hectopascals),
                timestamp: start.addingTimeInterval(Double(hour) * 3_600),
                source: .weather
            )
        }
        let histogram = PressureHistogram(readings: readings, source: .weather, unit: .hectopascals)
        let expected = [PressureRange(
            lowerBound: Measurement(value: 1_012, unit: .hectopascals),
            upperBound: Measurement(value: 1_014, unit: .hectopascals),
            count: 2
        )]

        let actual = histogram.ranges(atMost: 0)

        #expect(actual == expected)
    }

    @Test func noReadingsAreNoRanges() {
        let histogram = PressureHistogram(readings: [], source: .weather, unit: .hectopascals)

        let actual = histogram.ranges(atMost: 6)

        #expect(actual.isEmpty)
    }

    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message.
    @Test("Any histogram's ranges hold its buckets as a naive sum does", .tags(.randomized))
    func anyHistogramsRangesMatchTheReference() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let start = Date(timeIntervalSince1970: 1_797_379_200)
            let unit: PressureUnit = generator.bernoulli(0.5) ? .hectopascals : .inchesOfMercury
            var readings: [PressureReading] = []
            for hour in 0 ..< generator.integer(in: 0 ... 80) {
                let hundredths = unit == .hectopascals ? generator.integer(in: 98_000 ... 104_000) : generator.integer(in: 2_900 ... 3_100)
                let pressure = Measurement(value: Double(hundredths) / 100, unit: unit.dimension)
                readings.append(PressureReading(pressure: pressure, timestamp: start.addingTimeInterval(Double(hour) * 3_600), source: .weather))
            }
            let limit = generator.integer(in: 1 ... 8)
            let histogram = PressureHistogram(readings: readings, source: .weather, unit: unit)

            let sut = histogram.ranges(atMost: limit)

            let expectedCounts: [Int] = sut.map { range in
                let held = histogram.buckets.filter { bucket in
                    let middle: Double = (bucket.lowerBound.value + bucket.upperBound.value) / 2
                    return range.lowerBound.value <= middle && middle < range.upperBound.value
                }
                return held.map(\.count).reduce(0, +)
            }
            let joins: [Double] = zip(sut, sut.dropFirst()).map { pair in
                let (range, next) = pair
                return abs(range.upperBound.value - next.lowerBound.value)
            }
            #expect(sut.map(\.count) == expectedCounts, "seed \(seed)")
            let rangesTotal: Int = sut.map(\.count).reduce(0, +)
            let bucketsTotal: Int = histogram.buckets.map(\.count).reduce(0, +)
            #expect(rangesTotal == bucketsTotal, "seed \(seed)")
            #expect(sut.count <= limit, "seed \(seed)")
            #expect(joins.allSatisfy { $0 < 1e-9 }, "seed \(seed)")
            #expect(histogram.buckets.isEmpty == sut.isEmpty, "seed \(seed)")
        }
    }
}
