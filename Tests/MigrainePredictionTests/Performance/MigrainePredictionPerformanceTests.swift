// How long fitting a kind's model takes, in an optimized build: the service fits each kind's model
// to up to a year of hours, again whenever the hour moves, and Newton's steps over the widest
// feature set (245 columns) are the heaviest work the risk does.
//
// Only public API, and no mocks, so the test builds and runs under --config=release. The features
// are drawn from a SwiftPRNG generator through its platform-stable draws, so every run fits the
// same history.

import Foundation
import Generators
import MigrainePrediction
import Sampling
import Testing
import TrainingSetModule

// The debug bound on the fit (90 s, below) needs more than the release build's minute; Swift
// Testing's minute granularity leaves room for drawing the year of examples too.
#if DEBUG
private let suiteTimeLimit = TimeLimitTrait.Duration.minutes(3)
#else
private let suiteTimeLimit = TimeLimitTrait.Duration.minutes(1)
#endif

@Suite("MigrainePrediction: performance", .timeLimit(suiteTimeLimit))
struct MigrainePredictionPerformanceTests {
    // A year of hours with 40 migraines, so the predictor takes the widest feature set, and every
    // weather, forecast and air quality feature drawn at every hour (the barometer's missing at one
    // hour in four), so every column varies and Newton's steps solve the whole width.
    @Test func aYearOfHoursAtTheWidestFeatureSetFitsInUnderFiveSeconds() throws {
        var generator = Xoshiro256StarStar(seed: 89)
        let hours = 365 * 24
        let starts = Set((0 ..< 40).map { 200 + $0 * 213 })
        func change(_ spread: Double) -> Double { generator.uniform(in: -spread ..< spread) }
        func condition(_ spread: Double) -> TrainingExample.ConditionFeatures {
            TrainingExample.ConditionFeatures(
                threeHourChange: change(spread),
                sixHourChange: change(spread),
                twelveHourChange: change(spread),
                twentyFourHourChange: change(spread)
            )
        }
        func ahead(_ spread: Double) -> TrainingExample.ChangesAhead {
            TrainingExample.ChangesAhead(sixHourChange: change(spread), twelveHourChange: change(spread), twentyFourHourChange: change(spread))
        }
        func air(_ top: Double) -> TrainingExample.AirQualityValueFeatures {
            TrainingExample.AirQualityValueFeatures(level: generator.uniform(in: 0 ..< top), twentyFourHourChange: change(top / 4))
        }
        let examples = (0 ..< hours).map { (hour: Int) -> TrainingExample in
            let weather = TrainingExample.SeriesFeatures(
                level: 1_013 + change(15),
                rateOfChange: change(1),
                threeHourChange: change(4),
                sixHourChange: change(6),
                twelveHourChange: change(9),
                twentyFourHourChange: change(12)
            )
            let barometer = hour % 4 == 0 ? nil : TrainingExample.SeriesFeatures(
                level: 1_000 + change(15),
                rateOfChange: change(1),
                threeHourChange: change(4),
                sixHourChange: change(6),
                twelveHourChange: change(9),
                twentyFourHourChange: change(12)
            )
            let conditions = TrainingExample.WeatherConditionsFeatures(
                temperature: condition(8),
                dewPoint: condition(8),
                apparentTemperature: condition(10),
                relativeHumidity: condition(30),
                cloudCover: condition(50),
                windSpeed: condition(20),
                windGusts: condition(30)
            )
            let forecast = TrainingExample.ForecastFeatures(
                pressure: ahead(12),
                pressureLow: TrainingExample.LowAhead(change: -abs(change(12)), hoursToLow: generator.integer(in: 0 ... 23)),
                temperature: ahead(8),
                relativeHumidity: ahead(30)
            )
            let airQuality = TrainingExample.AirQualityFeatures(
                pm25: air(50),
                pm10: air(80),
                ozone: air(200),
                nitrogenDioxide: air(60),
                usAirQualityIndex: air(150),
                grassPollen: air(70)
            )
            let angle = Double(hour % 24) / 24 * 2 * Double.pi
            let time = TrainingExample.TimeFeatures(
                hourSine: sin(angle),
                hourCosine: cos(angle),
                weekdaySine: 0,
                weekdayCosine: 1,
                isWeekend: hour / 24 % 7 >= 5,
                isHoliday: false
            )
            return TrainingExample(
                hour: Date(timeIntervalSince1970: Double(hour) * 3_600),
                features: TrainingExample.Features(
                    weather: weather,
                    barometer: barometer,
                    conditions: conditions,
                    forecast: forecast,
                    airQuality: airQuality,
                    time: time
                ),
                label: starts.contains { $0 > hour && $0 <= hour + 24 }
            )
        }
        // The Newton steps are dense linear algebra, which a debug build runs about thirty times slower
        // (20 to 30 s), so `just test` checks only that the fit doesn't blow up (about 3 times that) and
        // `just test-release` holds it to 5 s.
        #if DEBUG
        let limit = Duration.seconds(90)
        #else
        let limit = Duration.seconds(5)
        #endif
        let probabilities = 0.0 ... 1.0

        let clock = ContinuousClock()
        let began = clock.now
        let actual = MigrainePredictor(examples: examples, migrainesLogged: starts.count, loggingStart: .distantPast)
        let took = clock.now - began

        guard case .bayesianLogisticRegression(let model) = actual else {
            Issue.record("Expected a fitted model, got \(actual)")
            return
        }
        let risk = model.risk(of: examples[examples.count - 1].features, migrainesLogged: starts.count)
        #expect(probabilities.contains(risk.probability))
        #expect(took < limit, "took \(took)")
    }
}
