// How long each stage of the Insights and Home screens' loads takes over a realistic history, in an
// optimized build: a year and four weeks of hourly weather readings with their conditions and air
// quality, three weeks of the barometer's readings a minute, and ten entries of two kinds. The
// stages are those InsightsView and MigraineRiskService run each time they work their answers out:
// the log's read, the history's read (every record opened), the training set, the insights of each
// kind, and the risk's fit, recent example and match. Each stage's time is printed, so a run's log
// holds the numbers, and bounded loosely, so a regression of an order of magnitude fails.
//
// Only public API, and no mocks, so the test builds and runs under --config=release; the stores are
// the in-memory ones the modules ship, sealed under a key made for the process. The weather and the
// barometer are drawn from a SwiftPRNG generator through its platform-stable draws, so every run
// reads the same history.

import Afluent
import BarometerService
import DependencyInjection
import Foundation
import Generators
import InsightsModule
import MigraineLog
import MigrainePrediction
import PressureHistory
import Sampling
import Testing
import TrainingSetModule

// Every stage's debug bound is 3 times its release one (debugFactor, below), about 340 s if each
// stage took up its bound, so the suite's limit is 10 minutes in debug and stays 5 in release.
#if DEBUG
private let suiteTimeLimit = TimeLimitTrait.Duration.minutes(10)
#else
private let suiteTimeLimit = TimeLimitTrait.Duration.minutes(5)
#endif

@Suite("Screen loads: performance", .timeLimit(suiteTimeLimit))
struct ScreenLoadPerformanceTests {
    @Test func eachStageOfTheInsightsAndRiskLoadsOverAYearOfHistoryStaysWithinItsBound() async throws {
        let now = Date(timeIntervalSince1970: 1_798_761_600)
        let hour: TimeInterval = 3_600
        let day: TimeInterval = 86_400
        let place = Coordinate(latitude: 40.76, longitude: -111.89)
        var generator = Xoshiro256StarStar(seed: 97)
        let weatherHours = Int((365 + 28 + 4) * 24)
        var pressure = 1_013.0
        let weather = (0 ..< weatherHours).map { index in
            pressure = min(1_040, max(985, pressure + generator.uniform(in: -1.2 ..< 1.2)))
            let timestamp = now.addingTimeInterval(-Double(weatherHours - index) * hour)
            return PressureReading(
                pressure: Measurement(value: pressure, unit: .hectopascals),
                timestamp: timestamp,
                source: .weather,
                location: place,
                conditions: WeatherConditions(
                    temperature: Measurement(value: generator.uniform(in: -5 ..< 30), unit: .celsius),
                    relativeHumidity: generator.uniform(in: 20 ..< 95),
                    dewPoint: Measurement(value: generator.uniform(in: -10 ..< 15), unit: .celsius),
                    apparentTemperature: Measurement(value: generator.uniform(in: -8 ..< 32), unit: .celsius),
                    windSpeed: Measurement(value: generator.uniform(in: 0 ..< 30), unit: .kilometersPerHour),
                    windGusts: Measurement(value: generator.uniform(in: 0 ..< 60), unit: .kilometersPerHour),
                    precipitation: Measurement(value: generator.bernoulli(0.1) ? generator.uniform(in: 0 ..< 5) : 0, unit: .millimeters),
                    cloudCover: generator.uniform(in: 0 ..< 100)
                ),
                airQuality: AirQuality(
                    pm25: generator.uniform(in: 0 ..< 40),
                    pm10: generator.uniform(in: 0 ..< 60),
                    ozone: generator.uniform(in: 0 ..< 150),
                    nitrogenDioxide: generator.uniform(in: 0 ..< 40),
                    usAirQualityIndex: generator.uniform(in: 0 ..< 120),
                    alderPollen: 0,
                    birchPollen: 0,
                    grassPollen: generator.uniform(in: 0 ..< 60),
                    mugwortPollen: 0,
                    olivePollen: 0,
                    ragweedPollen: generator.uniform(in: 0 ..< 20)
                ),
                elevation: Measurement(value: 1_300, unit: .meters),
                retrievedAt: timestamp.addingTimeInterval(2 * hour)
            )
        }
        let barometerMinutes = 21 * 24 * 60
        let barometer = (0 ..< barometerMinutes).map { index in
            PressureReading(
                pressure: Measurement(value: 870 + generator.uniform(in: -3 ..< 3), unit: .hectopascals),
                timestamp: now.addingTimeInterval(-Double(barometerMinutes - index) * 60),
                source: .barometer,
                location: place,
                deviceFamily: .iPhone
            )
        }
        let migraineDays = [3.2, 11.5, 19.1, 33.7, 48.3, 61.9, 80.4, 102.6]
        let headacheDays = [27.8, 95.2]
        let entries = migraineDays.map { MigraineEntry(start: now.addingTimeInterval(-$0 * day), kind: .migraine) }
            + headacheDays.map { MigraineEntry(start: now.addingTimeInterval(-$0 * day), kind: .headache) }
        let history = Container.pressureHistoryStore()
        let log = Container.migraineLogStore()
        for batch in stride(from: 0, to: weather.count, by: 1_000) {
            try await history.append(Array(weather[batch ..< min(batch + 1_000, weather.count)])).execute()
        }
        for batch in stride(from: 0, to: barometer.count, by: 1_000) {
            try await history.append(Array(barometer[batch ..< min(batch + 1_000, barometer.count)])).execute()
        }
        for entry in entries {
            try await log.append(entry).execute()
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let analysisSpan: TimeInterval = (365 + 28) * day
        let featureSpan: TimeInterval = 73 * hour
        let insightHours = now.addingTimeInterval(-analysisSpan) ..< now
        let insightRead = DateInterval(start: insightHours.lowerBound.addingTimeInterval(-featureSpan), end: now)
        let trainedThrough = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / hour).rounded(.down) * hour).addingTimeInterval(-24 * hour)
        let trainingHours = trainedThrough.addingTimeInterval(-365 * day) ..< trainedThrough
        let trainingRead = DateInterval(
            start: trainingHours.lowerBound.addingTimeInterval(-featureSpan),
            end: trainedThrough.addingTimeInterval(24 * hour)
        )
        // A debug build reads, seals and builds features unoptimized: the training sets take about 4 s
        // there against their 10 s bound, so a busy machine can pass it. `just test` holds each stage
        // to 3 times its bound, which still fails a blow-up, and `just test-release` to the bound itself.
        #if DEBUG
        let debugFactor = 3
        #else
        let debugFactor = 1
        #endif
        let clock = ContinuousClock()
        struct StageTime {
            let stage: String
            let took: Duration
            let limit: Duration
        }
        var times: [StageTime] = []
        func measure<T>(_ stage: String, limit: Duration, _ body: () async throws -> T) async rethrows -> T {
            let began = clock.now
            let result = try await body()
            times.append(StageTime(stage: stage, took: clock.now - began, limit: limit * debugFactor))
            return result
        }

        let logged = try await measure("Log read (every entry)", limit: .seconds(1)) {
            try await log.entries(in: DateInterval(start: .distantPast, end: now)).execute()
        }
        let insightEntries = try await measure("History read, Insights' span (a year and 4 weeks)", limit: .seconds(30)) {
            try await history.entries(in: insightRead).execute()
        }
        let examples = try await measure("Insights: training set of the span", limit: .seconds(10)) {
            try TrainingSet(entries: insightEntries, migraineStarts: [], hours: insightHours, calendar: calendar).examples
        }
        let loggingStart = Insights.loggingStart(of: logged) ?? now
        let kinds = Dictionary(grouping: logged.sorted { $0.start > $1.start }, by: \.kind.category)
        let insights = try await measure("Insights: every kind's analysis", limit: .seconds(10)) {
            try kinds.keys.sorted().map { kind in
                try Insights(examples: examples, episodes: kinds[kind] ?? [], calendar: calendar, now: now, loggingStart: loggingStart)
            }
        }
        let trainingEntries = try await measure("Risk: history read, the fit's span (a year and 4 days)", limit: .seconds(30)) {
            try await history.entries(in: trainingRead).execute()
        }
        let migraines = kinds[PainKind.migraine.category] ?? []
        let trainingSet = try await measure("Risk: labelled training set of the year", limit: .seconds(10)) {
            try TrainingSet(entries: trainingEntries, migraineStarts: migraines.map(\.start), hours: trainingHours, calendar: calendar)
        }
        let predictor = await measure("Risk: one kind's fit", limit: .seconds(10)) {
            MigrainePredictor(examples: trainingSet.examples, migrainesLogged: migraines.count, loggingStart: loggingStart)
        }
        let recent = try await measure("Risk: recent example (73 hours read, 3 hours built)", limit: .seconds(2)) {
            let read = try await history.entries(in: DateInterval(start: now.addingTimeInterval(-featureSpan), end: now)).execute()
            let hours = now.addingTimeInterval(-3 * hour) ..< now.addingTimeInterval(1)
            return try TrainingSet(entries: read, migraineStarts: [], hours: hours, calendar: calendar)
                .examples.last
        }
        let match = try await measure("Risk: match (weather-only training set and comparison)", limit: .seconds(10)) {
            let first = max(trainingHours.lowerBound, loggingStart)
            let matchHours = first ..< trainingHours.upperBound
            let matchExamples = try TrainingSet(entries: trainingEntries, migraineStarts: [], hours: matchHours, calendar: calendar).examples
            let current = try #require(recent)
            return MigraineMatch(
                examples: matchExamples,
                episodeStarts: migraines.map(\.start),
                now: current,
                loggingStart: loggingStart,
                calendar: calendar
            )
        }

        let report = times.map { "\($0.stage): \($0.took)" }.joined(separator: "\n")
        print("Screen load stages over \(weather.count) weather and \(barometer.count) barometer readings, \(logged.count) entries:\n\(report)")
        #expect(insights.count == kinds.count)
        _ = match
        if case .insufficientData = predictor {
            Issue.record("Expected a fitted model, got \(predictor)")
        }
        for time in times {
            #expect(time.took < time.limit, "\(time.stage) took \(time.took)")
        }
    }
}
