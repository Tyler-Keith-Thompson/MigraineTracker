import BarometerService
import Foundation
import Generators
import MigraineTrackerTestSupport
import PressureHistory
import PressureUnits
import PropertyBased
import Sampling
import Testing
@testable import PressureTimelineModule

// The weather conditions' lines in the moments. Timestamps count from 2026-12-16 00:00 UTC, a whole
// number of days since the reference date the buckets are aligned to.
@Suite(.timeLimit(.minutes(1)))
struct PressureMomentsConditionsTests {
    @Test func aMomentHoldsEachConditionsValueInIt() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [(20.0, 64.0), (22, 58)].enumerated().map { hour, values in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight + Double(hour) * 3_600,
                source: .weather,
                conditions: WeatherConditions(temperature: Measurement(value: values.0, unit: .celsius), relativeHumidity: values.1)
            ))
        }
        let moments = PressureMoments(
            timelines: [PressureTimeline(entries: entries, source: .weather, unit: .hectopascals)],
            conditions: [
                ConditionTimeline(entries: entries, condition: .temperature(.celsius)),
                ConditionTimeline(entries: entries, condition: .relativeHumidity)
            ],
            migraines: []
        )
        let expected = [
            PressureMoment.ConditionReading(condition: .temperature(.celsius), source: .weather, value: 22),
            PressureMoment.ConditionReading(condition: .relativeHumidity, source: .weather, value: 58)
        ]

        let actual = try #require(moments.moment(at: midnight + 3_600 + 600))

        #expect(actual.conditions == expected)
    }

    // The humidity is read at 00:00 alone; 01:00 has only the pressure.
    @Test func aConditionWithNoPointInTheMomentHasNoValue() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight,
                source: .weather,
                conditions: WeatherConditions(relativeHumidity: 64)
            )),
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_012, unit: .hectopascals),
                timestamp: midnight + 3_600,
                source: .weather
            ))
        ]
        let moments = PressureMoments(
            timelines: [PressureTimeline(entries: entries, source: .weather, unit: .hectopascals)],
            conditions: [ConditionTimeline(entries: entries, condition: .relativeHumidity)],
            migraines: []
        )
        let expected = [PressureMoment.ConditionReading(condition: .relativeHumidity, source: .weather, value: nil)]

        let actual = try #require(moments.moment(at: midnight + 3_600))

        #expect(actual.conditions == expected)
    }

    // The weather's pressure spans three years, so its buckets are three days wide; the humidity's,
    // over the first three hours, an hour. The first moment holds all three of the humidity's points.
    @Test func aConditionsValueInAWiderMomentIsTheMeanOfItsPointsInIt() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let pressure = [0.0, 1_095 * 86_400].map { offset in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight + offset,
                source: .weather
            ))
        }
        let humidity = [40.0, 50, 60].enumerated().map { hour, value in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight + Double(hour) * 3_600,
                source: .weather,
                conditions: WeatherConditions(relativeHumidity: value)
            ))
        }
        let moments = PressureMoments(
            timelines: [PressureTimeline(entries: pressure, source: .weather, unit: .hectopascals)],
            conditions: [ConditionTimeline(entries: humidity, condition: .relativeHumidity)],
            migraines: []
        )
        let expectedWidth: TimeInterval = 3 * 86_400
        let expected: [Double?] = [50]

        let actual = try #require(moments.moment(at: midnight))

        #expect(moments.width == expectedWidth)
        #expect(actual.conditions.map(\.value) == expected)
    }

    // No pressure line has a point, so the conditions' lines alone make the moments.
    @Test func aConditionsLineCountsTowardsTheWidthAndTheSpan() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [0.0, 5].map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight + hour * 3_600 + 120,
                source: .weather,
                conditions: WeatherConditions(relativeHumidity: 50)
            ))
        }
        let moments = PressureMoments(
            timelines: [PressureTimeline(entries: [], source: .barometer, unit: .hectopascals)],
            conditions: [ConditionTimeline(entries: entries, condition: .relativeHumidity)],
            migraines: []
        )
        let expectedWidth: TimeInterval = 3_600
        let expectedSpan = DateInterval(start: midnight, end: midnight + 6 * 3_600)

        #expect(moments.width == expectedWidth)
        #expect(moments.span == expectedSpan)
    }

    // The barometer's minutes and a humidity line with no point, whose width, an hour, would
    // otherwise be the widest.
    @Test func aConditionsLineWithNoPointLeavesTheWidthToTheOthersAndReadsNothing() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let barometer = (0 ..< 3).map { minute in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_001, unit: .hectopascals),
                timestamp: midnight + Double(minute) * 60,
                source: .barometer
            ))
        }
        let moments = PressureMoments(
            timelines: [PressureTimeline(entries: barometer, source: .barometer, unit: .hectopascals)],
            conditions: [ConditionTimeline(entries: barometer, condition: .relativeHumidity)],
            migraines: []
        )
        let expectedWidth: TimeInterval = 60
        let expected: [Double?] = [nil]

        let actual = try #require(moments.moment(at: midnight + 60))

        #expect(moments.width == expectedWidth)
        #expect(actual.conditions.map(\.value) == expected)
    }

    // The humidity is read at 00:00, 01:00 and 03:00; the pressure every hour, unbroken.
    @Test func aMomentWhereAConditionsLineBreaksIsAGapEdge() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = (0 ..< 4).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight + Double(hour) * 3_600,
                source: .weather,
                conditions: hour == 2 ? nil : WeatherConditions(relativeHumidity: 50)
            ))
        }
        let moments = PressureMoments(
            timelines: [PressureTimeline(entries: entries, source: .weather, unit: .hectopascals)],
            conditions: [ConditionTimeline(entries: entries, condition: .relativeHumidity)],
            migraines: []
        )
        let expected = [false, true, false, true]

        let actual = (0 ..< 4).map { moments.moment(at: midnight + Double($0) * 3_600)?.isGapEdge }

        #expect(actual == expected)
    }

    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message. Draws are
    // append-only: a new field draws last. Hourly humidities over up to two days with hours left out,
    // beside a barometer line of up to a few hours, so the moments are an hour or wider.
    @Test("A condition's value in any moment is the mean of its points that start in it", .tags(.randomized))
    func aConditionsValueIsTheMeanOfItsPointsInTheMoment() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let humidity = (0 ..< 48).compactMap { hour -> PressureHistoryEntry? in
                guard generator.bernoulli(0.7) else { return nil }
                return PressureHistoryEntry.reading(PressureReading(
                    pressure: Measurement(value: 1_013, unit: .hectopascals),
                    timestamp: midnight + Double(hour) * 3_600 + Double(generator.integer(in: 0 ... 3_599)),
                    source: .weather,
                    conditions: WeatherConditions(relativeHumidity: Double(generator.integer(in: 0 ... 100)))
                ))
            }
            let barometer = (0 ..< generator.integer(in: 0 ... 300)).map { minute in
                PressureHistoryEntry.reading(PressureReading(
                    pressure: Measurement(value: 1_000, unit: .hectopascals),
                    timestamp: midnight + Double(minute) * 60,
                    source: .barometer
                ))
            }
            let conditionTimeline = ConditionTimeline(entries: humidity, condition: .relativeHumidity)
            let moments = PressureMoments(
                timelines: [PressureTimeline(entries: barometer, source: .barometer, unit: .hectopascals)],
                conditions: [conditionTimeline],
                migraines: []
            )
            let date = midnight + Double(generator.integer(in: -3_600 ... 50 * 3_600))
            let points = conditionTimeline.segments.flatMap(\.points)

            let actual = moments.moment(at: date)

            guard let actual else {
                #expect(points.isEmpty && barometer.isEmpty, "seed \(seed)")
                return
            }
            let inside = points.filter { actual.interval.start <= $0.time && $0.time < actual.interval.end }.map(\.value)
            let expected = inside.isEmpty ? nil : inside.reduce(0, +) / Double(inside.count)
            #expect(actual.conditions.map(\.value) == [expected], "seed \(seed)")
        }
    }
}
