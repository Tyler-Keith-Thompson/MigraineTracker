// Property tests against a naive reference: every Health feature of every example by a scan of
// every sample, the sleep's sessions by merging the records begun by the hour in order of their
// starts and its overlaps by testing each piece between two boundaries, and the periods by comparing
// each flow start with all the others. Each test is self-contained; see
// TrainingSetHealthTests.swift for the hand-worked cases.

import BarometerService
import Foundation
import Generators
import HealthService
import MigraineTrackerTestSupport
import PressureHistory
import PropertyBased
import Sampling
import Testing
import TrainingSetModule

@Suite
struct TrainingSetHealthPropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds`
    // for `Gen<UInt64>.always(<seed>)`. Draws are append-only: a new field draws last.
    //
    // Whole numbers of seconds and whole values, so the sums come out exact in either order and the
    // reference's features equal the training set's.
    @Test(.tags(.randomized))
    func theHealthFeaturesAreAScanOfEverySampleKnownByTheHour() async throws {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 60, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            var zone = Calendar(identifier: .gregorian)
            zone.timeZone = generator.bernoulli(0.5) ? .gmt : TimeZone(identifier: "America/Chicago") ?? .gmt
            let calendar = zone
            let entries = (0 ..< 72).map { hour in
                PressureHistoryEntry.reading(PressureReading(
                    pressure: Measurement(value: 1_013, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                    source: .weather
                ))
            }
            let hours = midnight ..< midnight.addingTimeInterval(72 * 3_600)
            var samples: [HealthDataType: [HealthSample]] = [:]
            for type in HealthDataType.allCases {
                let span = type == .menstrualFlow ? -70 * 86_400 ... 4 * 86_400 : -3 * 86_400 ... 4 * 86_400
                samples[type] = (0 ..< generator.integer(in: 0 ... 30)).map { _ in
                    let start = midnight.addingTimeInterval(TimeInterval(generator.integer(in: span) / 600 * 600))
                    let length = TimeInterval(generator.integer(in: 0 ... 36) * 600)
                    // Now and then a damaged one: ending before it starts, or not a number.
                    let end = generator.bernoulli(0.03) ? start.addingTimeInterval(-600) : start.addingTimeInterval(length)
                    let value = generator.bernoulli(0.03) ? Double.nan : Double(generator.integer(in: 0 ... 9))
                    return HealthSample(start: start, end: end, value: value)
                }
            }
            let health = samples

            let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hours, calendar: calendar, health: HealthSamples(health))

            #expect(sut.examples.count == 72)
            for example in sut.examples {
                let expected = Self.reference(health, at: example.hour, in: calendar)
                #expect(example.features.health == expected, "seed \(seed), hour \(example.hour)")
            }
        }
    }

    @Test(.tags(.randomized))
    func withEveryHealthKindEmptyTheExamplesAreThePressuresAlone() async throws {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 100, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            var readings: [PressureReading] = []
            for hour in -30 ... 48 where generator.bernoulli(0.8) {
                readings.append(PressureReading(
                    pressure: Measurement(value: generator.uniform(in: 980.0 ..< 1_040.0), unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(Double(hour) * 3_600 - Double(generator.integer(in: 0 ... 40)) * 60),
                    source: generator.bernoulli(0.7) ? .weather : .barometer,
                    conditions: generator.bernoulli(0.5)
                        ? WeatherConditions(temperature: Measurement(value: generator.uniform(in: -10.0 ..< 30.0), unit: .celsius))
                        : WeatherConditions()
                ))
            }
            let entries = readings.map(PressureHistoryEntry.reading)
            let starts = (0 ..< generator.integer(in: 0 ... 4)).map { _ in
                midnight.addingTimeInterval(Double(generator.integer(in: 0 ... 48 * 3_600)))
            }
            let hours = midnight ..< midnight.addingTimeInterval(48 * 3_600)
            let empty = HealthSamples(Dictionary(uniqueKeysWithValues: HealthDataType.allCases.map { ($0, [HealthSample]()) }))
            let expected = try TrainingSet(entries: entries, migraineStarts: starts, hours: hours)

            let actual = try TrainingSet(entries: entries, migraineStarts: starts, hours: hours, health: empty)

            #expect(actual == expected, "seed \(seed)")
        }
    }

    // MARK: - The reference

    private static let day: TimeInterval = 86_400

    private static func reference(
        _ samples: [HealthDataType: [HealthSample]],
        at date: Date,
        in calendar: Calendar
    ) -> TrainingExample.HealthFeatures {
        let hour = date.timeIntervalSince1970
        let measured: Set<HealthDataType> = [
            .sleep, .heartRateVariability, .restingHeartRate, .respiratoryRate, .oxygenSaturation, .wristTemperature, .steps,
            .exerciseTime, .environmentalAudioExposure, .timeInDaylight, .caffeine, .alcoholicBeverages, .water
        ]
        func valid(_ type: HealthDataType) -> [HealthSample] {
            (samples[type] ?? []).filter { $0.value.isFinite && $0.end >= $0.start }
        }
        func moment(_ sample: HealthSample, _ type: HealthDataType) -> TimeInterval {
            (measured.contains(type) ? sample.end : sample.start).timeIntervalSince1970
        }
        func within(_ type: HealthDataType, after lower: TimeInterval, through upper: TimeInterval) -> [HealthSample] {
            valid(type).filter { moment($0, type) > lower && moment($0, type) <= upper }
        }
        func lowestOfLatest(_ found: [HealthSample], _ type: HealthDataType) -> Double? {
            guard let latest = found.map({ moment($0, type) }).max() else { return nil }
            return found.filter { moment($0, type) == latest }.map(\.value).min()
        }
        func sum(_ type: HealthDataType) -> Double? {
            let found = within(type, after: hour - day, through: hour)
            return found.isEmpty ? nil : found.reduce(0) { $0 + $1.value }
        }
        func level(_ type: HealthDataType) -> TrainingExample.HealthLevelFeatures? {
            guard let level = lowestOfLatest(within(type, after: hour - day, through: hour), type) else { return nil }
            let earlier = lowestOfLatest(within(type, after: hour - 2 * day, through: hour - day), type)
            return TrainingExample.HealthLevelFeatures(level: level, twentyFourHourChange: earlier.map { level - $0 })
        }
        func count(_ type: HealthDataType) -> Int? {
            let found = within(type, after: hour - day, through: hour)
            return found.isEmpty ? nil : found.count
        }
        let audio = within(.environmentalAudioExposure, after: hour - day, through: hour)
        let flowStarts = Set(valid(.menstrualFlow).filter { $0.value > 0 }.map(\.start.timeIntervalSince1970))
        let periodStarts = flowStarts.filter { start in !flowStarts.contains { $0 < start && $0 >= start - 2 * day } }
        let daysSince = periodStarts.filter { $0 <= hour }.max().map { (hour - $0) / day }.flatMap { $0 <= 60 ? $0 : nil }
        let dayStart = calendar.startOfDay(for: date).timeIntervalSince1970
        let today = valid(.menstrualFlow).filter { $0.start.timeIntervalSince1970 >= dayStart && $0.start.timeIntervalSince1970 <= hour }
        let tracked = valid(.menstrualFlow).contains {
            $0.start.timeIntervalSince1970 > dayStart - 60 * day && $0.start.timeIntervalSince1970 < dayStart
        }
        let flowToday: Bool? = tracked ? today.contains { $0.value > 0 } : nil
        return TrainingExample.HealthFeatures(
            sleepHours: referenceSleep(valid(.sleep), at: hour),
            heartRateVariability: level(.heartRateVariability),
            restingHeartRate: level(.restingHeartRate),
            respiratoryRate: level(.respiratoryRate),
            oxygenSaturation: level(.oxygenSaturation),
            wristTemperature: level(.wristTemperature),
            steps: sum(.steps),
            exerciseMinutes: sum(.exerciseTime),
            environmentalAudioExposure: audio.isEmpty ? nil : audio.reduce(0) { $0 + $1.value } / Double(audio.count),
            daylightMinutes: sum(.timeInDaylight),
            caffeine: sum(.caffeine),
            alcoholicBeverages: sum(.alcoholicBeverages),
            water: sum(.water),
            menstrualFlowToday: flowToday,
            daysSincePeriodStarted: daysSince,
            stateOfMindValence: lowestOfLatest(within(.stateOfMind, after: hour - day, through: hour), .stateOfMind),
            nausea: count(.nausea),
            dizziness: count(.dizziness),
            fatigue: count(.fatigue),
            appetiteChanges: count(.appetiteChanges),
            moodChanges: count(.moodChanges)
        )
    }

    /// The hours of the longest session of `asleep` over by `hour` that ended in the 18 hours up to
    /// it: the records begun by `hour` in order of their starts, each joining the session before it
    /// when it starts less than 2 hours after that session's latest end; a session is over when
    /// every record of it ended by `hour`.
    private static func referenceSleep(_ asleep: [HealthSample], at hour: TimeInterval) -> Double? {
        let begun = asleep
            .map { (start: $0.start.timeIntervalSince1970, end: $0.end.timeIntervalSince1970) }
            .filter { $0.start <= hour }
            .sorted { $0.start < $1.start }
        var sessions: [[(start: TimeInterval, end: TimeInterval)]] = []
        for record in begun {
            if let last = sessions.last, let end = last.map(\.end).max(), record.start - end < 2 * 3_600 {
                sessions[sessions.count - 1].append(record)
            } else {
                sessions.append([record])
            }
        }
        let over = sessions.filter { session in
            let end = session.map(\.end).max() ?? .infinity
            return end <= hour && end > hour - 18 * 3_600
        }
        return over.map(covered).max().map { $0 / 3_600 }
    }

    /// How long `spans` cover: each piece between two of their boundaries counts when any of them
    /// covers its middle.
    private static func covered(_ spans: [(start: TimeInterval, end: TimeInterval)]) -> TimeInterval {
        let boundaries = Set(spans.flatMap { [$0.start, $0.end] }).sorted()
        var covered: TimeInterval = 0
        for (from, to) in zip(boundaries, boundaries.dropFirst()) {
            let middle = (from + to) / 2
            if spans.contains(where: { $0.start <= middle && middle <= $0.end }) {
                covered += to - from
            }
        }
        return covered
    }
}
