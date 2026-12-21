// A guard against overfitting: a model fitted to weather that has nothing to do with the migraines
// must call little of the weather after it high. Each test is self-contained.

import Foundation
import Generators
import MigraineTrackerTestSupport
import Sampling
import Testing
import TrainingSetModule
@testable import MigrainePrediction

@Suite("MigrainePrediction: weather unrelated to migraines", .timeLimit(.minutes(1)))
struct UnrelatedWeatherTests {
    // Seeded, drawn through SwiftPRNG's platform-stable draws, so each seed is the same weather and
    // the same migraines on every platform. Each series wanders as weather does, each hour's value
    // most of the last one's plus a uniform step, and the migraines start at hours drawn apart from
    // it. The predictor is fitted to the first days and asked about the 30 after, which it never saw;
    // below 30 migraines it weighs the pressure and what follows it, at 30 the conditions too. One
    // and two migraines in a week are where a person starts, and where a model that counts each
    // hour as a whole observation called about one hour in ten high.
    //
    // The bound is on the mean over ten seeds, as a few migraines can fall where any weather would
    // single them out, and one seed's share is heavy-tailed. Five percent: the predictor as it is
    // calls none of these hours high.
    @Test(
        "A model of weather unrelated to the migraines calls little of the weather after it high",
        .tags(.randomized),
        arguments: [(migraines: 1, days: 7), (migraines: 2, days: 7), (migraines: 1, days: 60), (migraines: 5, days: 60), (migraines: 30, days: 180)]
    )
    func aModelOfUnrelatedWeatherCallsLittleOfItHigh(migraines: Int, days: Int) async {
        @Sendable func shareCalledHigh(seed: UInt64) -> Double {
            var generator = Xoshiro256StarStar(seed: seed)
            let hours = (days + 30) * 24
            func series(around mean: Double, persistence: Double, step: Double) -> [Double] {
                var value = mean
                return (0 ..< hours).map { _ in
                    value = mean + persistence * (value - mean) + generator.uniform(in: -step ..< step)
                    return value
                }
            }
            let pressure = series(around: 1_013, persistence: 0.995, step: 1)
            let temperature = series(around: 15, persistence: 0.98, step: 1)
            let dewPoint = series(around: 10, persistence: 0.98, step: 0.8)
            let apparent = series(around: 15, persistence: 0.98, step: 1.2)
            let humidity = series(around: 60, persistence: 0.95, step: 4).map { min(max($0, 0), 100) }
            let cloudCover = series(around: 50, persistence: 0.9, step: 15).map { min(max($0, 0), 100) }
            let wind = series(around: 10, persistence: 0.9, step: 3).map { max($0, 0) }
            let gusts = zip(wind, series(around: 5, persistence: 0.8, step: 2)).map { $0 * 1.5 + max($1, 0) }
            let rain = (0 ..< hours).map { _ in generator.bernoulli(0.08) ? generator.uniform(in: 0 ..< 4) : 0 }
            var starts: Set<Int> = []
            while starts.count < migraines {
                starts.insert(generator.integer(in: 48 ..< days * 24))
            }
            func change(_ values: [Double], at hour: Int, over back: Int) -> Double? {
                hour >= back ? values[hour] - values[hour - back] : nil
            }
            func condition(_ values: [Double], at hour: Int) -> TrainingExample.ConditionFeatures {
                TrainingExample.ConditionFeatures(
                    threeHourChange: change(values, at: hour, over: 3),
                    sixHourChange: change(values, at: hour, over: 6),
                    twelveHourChange: change(values, at: hour, over: 12),
                    twentyFourHourChange: change(values, at: hour, over: 24)
                )
            }
            func total(at hour: Int, over back: Int) -> Double? {
                hour >= back - 1 ? rain[(hour - back + 1) ... hour].reduce(0, +) : nil
            }
            func features(at hour: Int) -> TrainingExample.Features {
                TrainingExample.Features(
                    weather: .init(
                        level: pressure[hour],
                        rateOfChange: change(pressure, at: hour, over: 1),
                        threeHourChange: change(pressure, at: hour, over: 3),
                        sixHourChange: change(pressure, at: hour, over: 6),
                        twelveHourChange: change(pressure, at: hour, over: 12),
                        twentyFourHourChange: change(pressure, at: hour, over: 24)
                    ),
                    barometer: nil,
                    conditions: .init(
                        temperature: condition(temperature, at: hour),
                        dewPoint: condition(dewPoint, at: hour),
                        apparentTemperature: condition(apparent, at: hour),
                        relativeHumidity: condition(humidity, at: hour),
                        cloudCover: condition(cloudCover, at: hour),
                        windSpeed: condition(wind, at: hour),
                        windGusts: condition(gusts, at: hour),
                        precipitation: .init(
                            lastHour: rain[hour],
                            threeHourTotal: total(at: hour, over: 3),
                            sixHourTotal: total(at: hour, over: 6),
                            twelveHourTotal: total(at: hour, over: 12),
                            twentyFourHourTotal: total(at: hour, over: 24)
                        )
                    )
                )
            }
            let examples = (0 ..< days * 24).map { (hour: Int) -> TrainingExample in
                TrainingExample(
                    hour: Date(timeIntervalSince1970: Double(hour) * 3_600),
                    features: features(at: hour),
                    label: starts.contains { $0 > hour && $0 <= hour + 24 }
                )
            }
            // A model that doesn't fit gives no risk, which this test means to measure: every hour
            // counts as high then, so it fails the bound.
            guard case .bayesianLogisticRegression(let model) = MigrainePredictor(
                examples: examples,
                migrainesLogged: migraines,
                loggingStart: Date(timeIntervalSince1970: 0)
            ) else {
                return 1
            }
            let heldOut = (days * 24 ..< hours).map { model.risk(of: features(at: $0), migrainesLogged: migraines) }
            let high = Double(heldOut.filter { $0.level == .high }.count) / Double(heldOut.count)
            return high
        }
        let seeds: ClosedRange<UInt64> = 1 ... 10
        let bound = 0.05

        // Each seed in a task of its own: the fits are pure and independent, and together they would
        // take most of the time limit one after another.
        let shares = await withTaskGroup(of: Double.self) { group in
            for seed in seeds {
                group.addTask { shareCalledHigh(seed: seed) }
            }
            return await group.reduce(into: []) { $0.append($1) }
        }

        let actual = shares.reduce(0, +) / Double(shares.count)
        #expect(actual <= bound, "\(migraines) migraines: \(shares.sorted())")
    }
}
