import BarometerService
import Foundation
import Generators
import MigraineTrackerTestSupport
import PressureHistory
import PropertyBased
import Sampling
import Testing
@testable import TrainingSetModule

// Timestamps count from 2026-12-16 00:00 UTC, a whole hour since 1970. Values are written in
// quarters, so every change between them is exact in a double.
@Suite
struct TrainingSetForecastHourTests {
    // The history holds hours -24 to 0; the forecast gives hours 0 to 6. Hour 0 is the history's, so
    // the forecast's hours begin at 1, each change reaching back into the history where the forecast
    // doesn't hold the earlier hour.
    @Test func eachForecastHourReadsItsChangesFromTheHistoryBeforeIt() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let history = (-24 ... 0).map { (hour: Int) -> PressureHistoryEntry in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather,
                conditions: WeatherConditions(temperature: Measurement(value: 10, unit: .celsius), relativeHumidity: 50)
            ))
        }
        let forecast = (0 ... 6).map { (hour: Int) -> PressureReading in
            PressureReading(
                pressure: Measurement(value: 1_013 - Double(hour) * 0.25, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .forecast,
                conditions: WeatherConditions(
                    temperature: Measurement(value: 10 - Double(hour) * 0.5, unit: .celsius),
                    relativeHumidity: 50 + Double(hour)
                )
            )
        }
        let hours = midnight ..< midnight.addingTimeInterval(3_600)
        let expectedHours = (1 ... 6).map { midnight.addingTimeInterval(Double($0) * 3_600) }
        let expectedSixth = TrainingExample.Features(
            weather: .init(
                level: 1_011.5,
                rateOfChange: -0.25,
                threeHourChange: -0.75,
                sixHourChange: -1.5,
                twelveHourChange: -1.5,
                twentyFourHourChange: -1.5
            ),
            barometer: nil,
            conditions: .init(
                temperature: .init(level: 7, threeHourChange: -1.5, sixHourChange: -3, twelveHourChange: -3, twentyFourHourChange: -3),
                relativeHumidity: .init(level: 56, threeHourChange: 3, sixHourChange: 6, twelveHourChange: 6, twentyFourHourChange: 6)
            )
        )

        let sut = try TrainingSet(entries: history, migraineStarts: [], hours: hours, forecast: forecast)

        #expect(sut.forecastHours.map(\.hour) == expectedHours)
        #expect(sut.forecastHours.last?.features == expectedSixth)
        #expect(sut.examples.count == 1)
    }

    @Test func noForecastGivesNoForecastHours() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let history = [PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_013, unit: .hectopascals),
            timestamp: midnight,
            source: .weather
        ))]
        let hours = midnight ..< midnight.addingTimeInterval(3_600)

        let sut = try TrainingSet(entries: history, migraineStarts: [], hours: hours)

        #expect(sut.forecastHours.isEmpty)
    }

    // A reading of the weather passed as the forecast is passed over, and an hour the history holds is
    // the history's, not the forecast's, whichever range the examples were asked for.
    @Test func onlyTheForecastsReadingsOfHoursTheHistoryDoesntHoldMakeForecastHours() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let history = [0, 2].map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather
            ))
        }
        let forecast = [(1, PressureSource.forecast), (2, .forecast), (3, .weather), (4, .forecast)].map { hour, source in
            PressureReading(
                pressure: Measurement(value: 1_010, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: source
            )
        }
        let hours = midnight ..< midnight.addingTimeInterval(3_600)
        let expected = [1, 4].map { midnight.addingTimeInterval(Double($0) * 3_600) }

        let sut = try TrainingSet(entries: history, migraineStarts: [], hours: hours, forecast: forecast)

        let actual = sut.forecastHours.map(\.hour)
        #expect(actual == expected)
    }

    // The forecast's temperature without its humidity: the hour gives the temperature's features and
    // no humidity's, and no barometer's, air or context at all.
    @Test func aForecastHourGivesNothingButTheWeathersPressureTemperatureAndHumidity() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let forecast = [PressureReading(
            pressure: Measurement(value: 1_010, unit: .hectopascals),
            timestamp: midnight,
            source: .forecast,
            conditions: WeatherConditions(temperature: Measurement(value: 4, unit: .celsius), cloudCover: 80),
            airQuality: AirQuality(usAirQualityIndex: 120)
        )]
        let hours = midnight ..< midnight.addingTimeInterval(3_600)
        let expected = [TrainingExample.Features(
            weather: .init(
                level: 1_010, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
            ),
            barometer: nil,
            conditions: .init(
                temperature: .init(level: 4, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil)
            )
        )]

        let sut = try TrainingSet(entries: [], migraineStarts: [], hours: hours, forecast: forecast)

        let actual = sut.forecastHours.map(\.features)
        #expect(actual == expected)
    }

    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds` for
    // `Gen<UInt64>.always(<seed>)`. Against a reference that reads each value straight from the
    // readings: the forecast's hours are those it holds and the history doesn't, and each hour's
    // pressure and its 3-hour change come from the history first, then the forecast.
    @Test("Forecast hours match a reference read from the readings", .tags(.randomized))
    func forecastHoursMatchAReferenceReadFromTheReadings() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let historyHours = (-6 ... 6).filter { _ in generator.bernoulli(0.5) }
            let forecastHours = (-6 ... 6).filter { _ in generator.bernoulli(0.6) }
            var historyLevels: [Int: Double] = [:]
            for hour in historyHours {
                historyLevels[hour] = 1_000 + Double(generator.integer(in: 0 ... 80)) / 4
            }
            var forecastLevels: [Int: Double] = [:]
            for hour in forecastHours {
                forecastLevels[hour] = 1_000 + Double(generator.integer(in: 0 ... 80)) / 4
            }
            let history = historyHours.map { hour in
                PressureHistoryEntry.reading(PressureReading(
                    pressure: Measurement(value: historyLevels[hour] ?? 0, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                    source: .weather
                ))
            }
            let forecast = forecastHours.map { hour in
                PressureReading(
                    pressure: Measurement(value: forecastLevels[hour] ?? 0, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                    source: .forecast
                )
            }
            func level(_ hour: Int) -> Double? {
                historyLevels[hour] ?? forecastLevels[hour]
            }
            func change(_ hour: Int) -> Double? {
                guard let now = level(hour), let then = level(hour - 3) else { return nil }
                return now - then
            }
            let onlyForecast = forecastHours.filter { historyLevels[$0] == nil }
            let expected = onlyForecast.map { [level($0), change($0)] }
            let expectedHours = onlyForecast.map { midnight.addingTimeInterval(Double($0) * 3_600) }

            let sut = try? TrainingSet(entries: history, migraineStarts: [], hours: midnight ..< midnight, forecast: forecast)

            let actual = sut?.forecastHours.map { [$0.features.weather.level, $0.features.weather.threeHourChange] }
            #expect(actual == expected)
            #expect(sut?.forecastHours.map(\.hour) == expectedHours)
        }
    }
}
