// Property tests: any history of weather conditions gives the condition features a naive reference
// gives, whatever order the entries come in. Each test is self-contained; see
// TrainingSetConditionsTests.swift for hand-worked cases.

import BarometerService
import Foundation
import Generators
import MigraineTrackerTestSupport
import PressureHistory
import PropertyBased
import Sampling
import Testing
@testable import TrainingSetModule

@Suite("TrainingSetModule: condition properties", .timeLimit(.minutes(1)))
struct TrainingSetConditionsPropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds`
    // for `Gen<UInt64>.always(<seed>)`. Draws are append-only: a new field draws last.
    // Over three days, weather readings fall mostly on the hour and otherwise up to 40 minutes either
    // side of it, often sharing a moment; most carry conditions, each condition present four times
    // in five, in quarters of its fixed unit or, now and then, in another unit or damaged. A few
    // barometer readings carry conditions too, which never count. So hours go missing inside every
    // change's and total's window.
    @Test("Any conditions give the features a naive reference gives, in any order", .tags(.randomized))
    func anyConditionsMatchTheReferenceInAnyOrder() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 300, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let midnight = 1_797_379_200
            let spanInHours = 72
            func quarters(in range: ClosedRange<Int>) -> Double? {
                guard generator.bernoulli(0.8) else { return nil }
                if generator.bernoulli(0.03) {
                    return [Double.nan, .infinity, -.infinity, 1e6, -1e6][generator.integer(in: 0 ... 4)]
                }
                return Double(generator.integer(in: range)) / 4
            }
            func conditions() -> WeatherConditions {
                let temperature = quarters(in: -440 ... 440)
                let humidity = quarters(in: -4 ... 404)
                let dewPoint = quarters(in: -440 ... 440)
                let apparent = quarters(in: -440 ... 440)
                let wind = quarters(in: -4 ... 2_004)
                let gusts = quarters(in: -4 ... 2_004)
                let precipitation = quarters(in: -4 ... 2_004)
                let cloudCover = quarters(in: -4 ... 404)
                let otherUnits = generator.bernoulli(0.1)
                return WeatherConditions(
                    temperature: temperature.map {
                        otherUnits ? Measurement(value: $0 * 9 / 5 + 32, unit: .fahrenheit) : Measurement(value: $0, unit: .celsius)
                    },
                    relativeHumidity: humidity,
                    dewPoint: dewPoint.map { Measurement(value: $0, unit: .celsius) },
                    apparentTemperature: apparent.map { Measurement(value: $0, unit: .celsius) },
                    windSpeed: wind.map {
                        otherUnits ? Measurement(value: $0, unit: .metersPerSecond) : Measurement(value: $0, unit: .kilometersPerHour)
                    },
                    windGusts: gusts.map { Measurement(value: $0, unit: .kilometersPerHour) },
                    precipitation: precipitation.map {
                        otherUnits ? Measurement(value: $0 / 25.4, unit: .inches) : Measurement(value: $0, unit: .millimeters)
                    },
                    cloudCover: cloudCover
                )
            }
            let entries = (0 ..< generator.integer(in: 0 ... 120)).map { _ in
                let source: PressureSource = generator.bernoulli(0.9) ? .weather : .barometer
                let hour = generator.integer(in: -26 ... spanInHours)
                let offset = generator.bernoulli(0.7) ? 0 : generator.integer(in: -2_400 ... 2_400)
                return PressureHistoryEntry.reading(PressureReading(
                    pressure: Measurement(value: Double(generator.integer(in: 99_000 ... 103_000)) / 100, unit: .hectopascals),
                    timestamp: Date(timeIntervalSince1970: Double(midnight + hour * 3_600 + offset)),
                    source: source,
                    conditions: generator.bernoulli(0.85) ? conditions() : nil
                ))
            }
            let lowerBound = midnight + generator.integer(in: -3_600 ... spanInHours * 3_600)
            let upperBound = lowerBound + generator.integer(in: 0 ... spanInHours * 3_600)
            let shuffledEntries = generator.shuffled(entries)
            let hours = Date(timeIntervalSince1970: Double(lowerBound)) ..< Date(timeIntervalSince1970: Double(upperBound))
            let expected = ReferenceConditions(entries: entries, lowerBound: lowerBound, upperBound: upperBound).features

            let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hours)
            let shuffled = try TrainingSet(entries: shuffledEntries, migraineStarts: [], hours: hours)

            let actual = sut.examples.map { ReferenceConditions.HourFeatures(hour: $0.hour, conditions: $0.features.conditions) }
            #expect(actual == expected, "seed \(seed)")
            #expect(shuffled.examples == sut.examples, "seed \(seed)")
        }
    }
}

/// The condition features worked out the slow, obvious way: for every whole hour of the range, in
/// whole seconds, that has a weather pressure, each condition's value found by looking through every
/// reading.
private struct ReferenceConditions {
    struct HourFeatures: Equatable {
        let hour: Date
        let conditions: TrainingExample.WeatherConditionsFeatures
    }

    var features: [HourFeatures] = []

    init(entries: [PressureHistoryEntry], lowerBound: Int, upperBound: Int) {
        let readings: [PressureReading] = entries.compactMap { entry in
            guard case .reading(let reading) = entry, reading.source == .weather else { return nil }
            return reading
        }
        func value(_ read: (WeatherConditions) -> Double?, plausible: ClosedRange<Double>, at hour: Int) -> Double? {
            let time = hour * 3_600
            var best: (second: Int, value: Double)?
            for reading in readings {
                let second = Int(reading.timestamp.timeIntervalSince1970)
                guard second <= time, time - second <= 1_800, let conditions = reading.conditions,
                      let value = read(conditions), value >= plausible.lowerBound, value <= plausible.upperBound
                else { continue }
                if let kept = best, kept.second > second || (kept.second == second && kept.value <= value) {
                    continue
                }
                best = (second, value)
            }
            return best?.value
        }
        func condition(
            _ read: @escaping (WeatherConditions) -> Double?,
            plausible: ClosedRange<Double>,
            at hour: Int
        ) -> TrainingExample.ConditionFeatures? {
            guard let now = value(read, plausible: plausible, at: hour) else { return nil }
            return TrainingExample.ConditionFeatures(
                level: now,
                threeHourChange: value(read, plausible: plausible, at: hour - 3).map { now - $0 },
                sixHourChange: value(read, plausible: plausible, at: hour - 6).map { now - $0 },
                twelveHourChange: value(read, plausible: plausible, at: hour - 12).map { now - $0 },
                twentyFourHourChange: value(read, plausible: plausible, at: hour - 24).map { now - $0 }
            )
        }
        func precipitation(at hour: Int) -> TrainingExample.PrecipitationFeatures? {
            let read: (WeatherConditions) -> Double? = { $0.precipitation?.converted(to: .millimeters).value }
            func total(_ hours: Int) -> Double? {
                var sum = 0.0
                for back in 0 ..< hours {
                    guard let value = value(read, plausible: 0 ... 500, at: hour - back) else { return nil }
                    sum += value
                }
                return sum
            }
            guard let lastHour = value(read, plausible: 0 ... 500, at: hour) else { return nil }
            return TrainingExample.PrecipitationFeatures(
                lastHour: lastHour,
                threeHourTotal: total(3),
                sixHourTotal: total(6),
                twelveHourTotal: total(12),
                twentyFourHourTotal: total(24)
            )
        }
        let temperatures: ClosedRange<Double> = -100 ... 100
        let percentages: ClosedRange<Double> = 0 ... 100
        let speeds: ClosedRange<Double> = 0 ... 500
        var hour = Self.ceilingDivision(lowerBound, 3_600)
        while hour * 3_600 < upperBound {
            defer { hour += 1 }
            let time = hour * 3_600
            let hasPressure = readings.contains { reading in
                let second = Int(reading.timestamp.timeIntervalSince1970)
                return second <= time && time - second <= 1_800
            }
            guard hasPressure else { continue }
            features.append(HourFeatures(
                hour: Date(timeIntervalSince1970: Double(time)),
                conditions: TrainingExample.WeatherConditionsFeatures(
                    temperature: condition({ $0.temperature?.converted(to: .celsius).value }, plausible: temperatures, at: hour),
                    dewPoint: condition({ $0.dewPoint?.converted(to: .celsius).value }, plausible: temperatures, at: hour),
                    apparentTemperature: condition({ $0.apparentTemperature?.converted(to: .celsius).value }, plausible: temperatures, at: hour),
                    relativeHumidity: condition({ $0.relativeHumidity }, plausible: percentages, at: hour),
                    cloudCover: condition({ $0.cloudCover }, plausible: percentages, at: hour),
                    windSpeed: condition({ $0.windSpeed?.converted(to: .kilometersPerHour).value }, plausible: speeds, at: hour),
                    windGusts: condition({ $0.windGusts?.converted(to: .kilometersPerHour).value }, plausible: speeds, at: hour),
                    precipitation: precipitation(at: hour)
                )
            ))
        }
    }

    private static func ceilingDivision(_ value: Int, _ divisor: Int) -> Int {
        let quotient = value / divisor
        return value % divisor > 0 ? quotient + 1 : quotient
    }
}
