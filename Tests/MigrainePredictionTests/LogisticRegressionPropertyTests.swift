// Property tests: any examples give the model a naive reference fits, and every probability it gives
// is one. Each test is self-contained; see LogisticRegressionTests.swift for hand-worked cases.

import Foundation
import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing
import TrainingSetModule
@testable import MigrainePrediction

@Suite("MigrainePrediction: properties", .timeLimit(.minutes(1)))
struct LogisticRegressionPropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds` for
    // `Gen<UInt64>.always(<seed>)`. Draws are append-only: a new field draws last.
    // Up to 100 examples, each feature missing one time in four and the barometer one in three, the
    // labels true two times in five; some draws give no examples, one label or fewer than 24 hours
    // before a migraine, which both must refuse. A tenth of the queries reach past the training's
    // spread, where both hold the scaled numbers to 5.
    @Test("Any examples give the model a naive reference fits", .tags(.randomized))
    func anyExamplesMatchTheReference() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            func series(level: Double) -> TrainingExample.SeriesFeatures {
                func change() -> Double? {
                    generator.bernoulli(0.25) ? nil : Double(generator.integer(in: -80 ... 80)) / 10
                }
                return TrainingExample.SeriesFeatures(
                    level: level,
                    rateOfChange: change(),
                    threeHourChange: change(),
                    sixHourChange: change(),
                    twelveHourChange: change(),
                    twentyFourHourChange: change()
                )
            }
            func features() -> TrainingExample.Features {
                let weather = series(level: Double(generator.integer(in: 98_000 ... 104_000)) / 100)
                let barometer = generator.bernoulli(1.0 / 3) ? nil : series(level: Double(generator.integer(in: 85_000 ... 103_000)) / 100)
                return TrainingExample.Features(weather: weather, barometer: barometer)
            }
            let examples = (0 ..< generator.integer(in: 0 ... 100)).map { hour in
                TrainingExample(hour: Date(timeIntervalSince1970: Double(hour) * 3_600), features: features(), label: generator.bernoulli(0.4))
            }
            let queries = (0 ..< 5).map { _ in
                let query = features()
                guard generator.bernoulli(0.1) else { return query }
                let far = TrainingExample.SeriesFeatures(
                    level: query.weather.level + 200,
                    rateOfChange: query.weather.rateOfChange,
                    threeHourChange: query.weather.threeHourChange,
                    sixHourChange: query.weather.sixHourChange,
                    twelveHourChange: query.weather.twelveHourChange,
                    twentyFourHourChange: query.weather.twentyFourHourChange
                )
                return TrainingExample.Features(weather: far, barometer: query.barometer)
            }
            let fitSeed = generator.next()
            let expected = ReferenceModel.fit(examples, seed: fitSeed).map { model in queries.map(model.probability) }

            let actual = Result { () throws(LogisticRegression.TrainingError) in try LogisticRegression(fitting: examples, seed: fitSeed) }
                .map { sut in queries.map(sut.probability) }

            switch (actual, expected) {
            case (.success(let actual), .success(let expected)):
                #expect(zip(actual, expected).allSatisfy { abs($0 - $1) < 1e-9 }, "seed \(seed): \(actual) against \(expected)")
            case (.failure(let actual), .failure(let expected)):
                #expect(actual == expected, "seed \(seed)")
            default:
                Issue.record("seed \(seed): \(actual) against \(expected)")
            }
        }
    }

    @Test("Every probability is between 0 and 1", .tags(.randomized))
    func everyProbabilityIsBetweenZeroAndOne() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 100, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let weights = (0 ..< 24).map { _ in generator.uniform(in: -50 ..< 50) }
            let sut = LogisticRegression(
                scaler: StandardScaler(
                    means: (0 ..< 12).map { _ in generator.uniform(in: -10 ..< 10) },
                    deviations: (0 ..< 12).map { _ in generator.uniform(in: 0.01 ..< 10) }
                ),
                weights: weights,
                bias: generator.uniform(in: -50 ..< 50)
            )
            let features = TrainingExample.Features(
                weather: .init(
                    level: generator.uniform(in: 900 ..< 1_100),
                    rateOfChange: generator.uniform(in: -20 ..< 20),
                    threeHourChange: nil,
                    sixHourChange: generator.uniform(in: -20 ..< 20),
                    twelveHourChange: nil,
                    twentyFourHourChange: generator.uniform(in: -20 ..< 20)
                ),
                barometer: generator.bernoulli(0.5) ? nil : .init(
                    level: generator.uniform(in: 800 ..< 1_100),
                    rateOfChange: nil,
                    threeHourChange: generator.uniform(in: -20 ..< 20),
                    sixHourChange: nil,
                    twelveHourChange: generator.uniform(in: -20 ..< 20),
                    twentyFourHourChange: nil
                )
            )

            let actual = sut.probability(of: features)

            #expect((0 ... 1).contains(actual), "seed \(seed)")
        }
    }
}

/// The model fitted the slow, obvious way, from the algorithm as LogisticRegression documents it:
/// every number written out, Foundation's exponential, and the shuffle as a Fisher–Yates loop.
private struct ReferenceModel {
    let means: [Double]
    let deviations: [Double]
    let weights: [Double]
    let bias: Double

    static func fit(_ examples: [TrainingExample], seed: UInt64) -> Result<ReferenceModel, LogisticRegression.TrainingError> {
        if examples.isEmpty {
            return .failure(.noExamples)
        }
        let positives = examples.filter(\.label).count
        if positives == 0 || positives == examples.count {
            return .failure(.oneLabel)
        }
        if positives < 24 {
            return .failure(.tooFewMigraineHours)
        }
        let raw = examples.map { numbers(of: $0.features) }
        var means: [Double] = []
        var deviations: [Double] = []
        for column in 0 ..< 12 {
            let present = raw.compactMap { $0[column] }
            means.append(mean(of: present))
            deviations.append(deviation(of: present, around: mean(of: present)))
        }
        let rows = raw.map { row(of: $0, means: means, deviations: deviations) }
        let total = Double(examples.count)
        let positiveWeight = total / (2 * Double(positives))
        let negativeWeight = total / (2 * Double(examples.count - positives))
        var generator = Xoshiro256StarStar(seed: seed)
        var order = Array(0 ..< examples.count)
        var weights = Array(repeating: 0.0, count: 24)
        var bias = 0.0
        for pass in 1 ... 30 {
            var offset = order.count - 1
            while offset >= 1 {
                order.swapAt(offset, generator.integer(in: 0 ... offset))
                offset -= 1
            }
            let rate = 0.01 / Double(pass)
            for index in order {
                var score = bias
                for column in 0 ..< 24 {
                    score += weights[column] * rows[index][column]
                }
                let probability = 1 / (1 + exp(-score))
                let label = examples[index].label ? 1.0 : 0.0
                let gradient = (examples[index].label ? positiveWeight : negativeWeight) * (probability - label)
                for column in 0 ..< 24 {
                    weights[column] -= rate * (gradient * rows[index][column] + 0.001 * weights[column])
                }
                bias -= rate * gradient
            }
        }
        return .success(ReferenceModel(means: means, deviations: deviations, weights: weights, bias: bias))
    }

    func probability(_ features: TrainingExample.Features) -> Double {
        let row = Self.row(of: Self.numbers(of: features), means: means, deviations: deviations)
        var score = bias
        for column in 0 ..< 24 {
            score += weights[column] * row[column]
        }
        return 1 / (1 + exp(-score))
    }

    private static func mean(of present: [Double]) -> Double {
        guard !present.isEmpty else { return 0 }
        var sum = 0.0
        for number in present {
            sum += number
        }
        return sum / Double(present.count)
    }

    private static func deviation(of present: [Double], around mean: Double) -> Double {
        guard !present.isEmpty else { return 1 }
        var squares = 0.0
        for number in present {
            squares += (number - mean) * (number - mean)
        }
        let spread = (squares / Double(present.count)).squareRoot()
        return spread >= 1e-9 * max(1, abs(mean)) ? spread : 1
    }

    private static func numbers(of features: TrainingExample.Features) -> [Double?] {
        let weather = features.weather
        let barometer = features.barometer
        return [
            weather.level, weather.rateOfChange, weather.threeHourChange,
            weather.sixHourChange, weather.twelveHourChange, weather.twentyFourHourChange,
            barometer?.level, barometer?.rateOfChange, barometer?.threeHourChange,
            barometer?.sixHourChange, barometer?.twelveHourChange, barometer?.twentyFourHourChange
        ]
    }

    private static func row(of numbers: [Double?], means: [Double], deviations: [Double]) -> [Double] {
        var row: [Double] = []
        for column in 0 ..< 12 {
            if let number = numbers[column] {
                let scaled = (number - means[column]) / deviations[column]
                row.append(scaled > 5 ? 5 : scaled < -5 ? -5 : scaled)
            } else {
                row.append(0)
            }
        }
        for column in 0 ..< 12 {
            row.append(numbers[column] == nil ? 1 : 0)
        }
        return row
    }
}
