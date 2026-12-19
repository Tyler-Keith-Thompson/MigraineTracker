import Afluent
import BarometerService
import DependencyInjection
import Foundation
import Logging
import RESTServiceURLSession
import Testing
import WeatherHistory

// Reaches the real Open-Meteo over the network (LIVE_TESTS: `just live-test`, never `just test`). It
// needs no credential. The place is Denver, whose station pressure is far below sea level's, so a
// value of the station's kind would fall outside the range checked. Every hour must come with every
// other value too, each within what the Earth's weather reaches in the units the request names, so
// a value in Fahrenheit or miles an hour, or a variable dropped, fails; and the ground's height
// must be Denver's, in metres.
@Suite(.timeLimit(.minutes(1)))
struct WeatherHistoryLiveTests {
    @Test func theForecastGivesTheHourlyWeatherForEachOfTheLastTwoDays() async throws {
        try await withTestContainer {
            Container.weatherHistoryTransport.useProduction()
            Container.RESTServiceURLSessionTransport.useProduction()
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.weatherHistoryService.useProduction()
            let now = Date()
            let end = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 3_600).rounded(.down) * 3_600)
            let interval = DateInterval(start: end.addingTimeInterval(-48 * 3_600), end: end)
            let expectedHours = 48
            let sut = Container.weatherHistoryService()

            let actual = try await sut.hourlyWeather(
                at: Coordinate(latitude: 39.74, longitude: -104.99),
                in: interval,
                from: .forecast
            ).execute()

            #expect(actual.count == expectedHours)
            #expect(actual.allSatisfy { (950 ... 1_060).contains($0.pressure.converted(to: .hectopascals).value) })
            #expect(actual.allSatisfy { reading in
                guard let conditions = reading.conditions,
                      let temperature = conditions.temperature?.converted(to: .celsius).value,
                      let dewPoint = conditions.dewPoint?.converted(to: .celsius).value,
                      let apparentTemperature = conditions.apparentTemperature?.converted(to: .celsius).value,
                      let relativeHumidity = conditions.relativeHumidity,
                      let windSpeed = conditions.windSpeed?.converted(to: .kilometersPerHour).value,
                      let windGusts = conditions.windGusts?.converted(to: .kilometersPerHour).value,
                      let precipitation = conditions.precipitation?.converted(to: .millimeters).value,
                      let cloudCover = conditions.cloudCover
                else { return false }
                return (-60 ... 50).contains(temperature) && (-80 ... 40).contains(dewPoint) && dewPoint <= temperature + 0.5
                    && (-70 ... 60).contains(apparentTemperature) && (0 ... 100).contains(relativeHumidity)
                    && (0 ... 300).contains(windSpeed) && (0 ... 400).contains(windGusts) && (0 ... 200).contains(precipitation)
                    && (0 ... 100).contains(cloudCover)
            })
            #expect(actual.allSatisfy { $0.source == .weather })
            // Denver's ground stands about 1,600 m up, which the answer's elevation gives in metres.
            #expect(actual.allSatisfy { reading in
                reading.elevation.map { (1_400 ... 1_800).contains($0.converted(to: .meters).value) } ?? false
            })
        }
    }

    // The first fill goes back 90 days, and asks the forecast for all of them.
    @Test func theForecastGivesTheHourlyWeatherForTheDayNinetyDaysAgo() async throws {
        try await withTestContainer {
            Container.weatherHistoryTransport.useProduction()
            Container.RESTServiceURLSessionTransport.useProduction()
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.weatherHistoryService.useProduction()
            let now = Date()
            let end = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 3_600).rounded(.down) * 3_600)
            let interval = DateInterval(start: end.addingTimeInterval(-90 * 86_400), duration: 24 * 3_600)
            let expectedHours = 24
            let sut = Container.weatherHistoryService()

            let actual = try await sut.hourlyWeather(
                at: Coordinate(latitude: 39.74, longitude: -104.99),
                in: interval,
                from: .forecast
            ).execute()

            #expect(actual.count == expectedHours)
            #expect(actual.allSatisfy { (950 ... 1_060).contains($0.pressure.converted(to: .hectopascals).value) })
            #expect(actual.allSatisfy { reading in
                guard let conditions = reading.conditions,
                      let temperature = conditions.temperature?.converted(to: .celsius).value,
                      let dewPoint = conditions.dewPoint?.converted(to: .celsius).value,
                      let apparentTemperature = conditions.apparentTemperature?.converted(to: .celsius).value,
                      let relativeHumidity = conditions.relativeHumidity,
                      let windSpeed = conditions.windSpeed?.converted(to: .kilometersPerHour).value,
                      let windGusts = conditions.windGusts?.converted(to: .kilometersPerHour).value,
                      let precipitation = conditions.precipitation?.converted(to: .millimeters).value,
                      let cloudCover = conditions.cloudCover
                else { return false }
                return (-60 ... 50).contains(temperature) && (-80 ... 40).contains(dewPoint) && dewPoint <= temperature + 0.5
                    && (-70 ... 60).contains(apparentTemperature) && (0 ... 100).contains(relativeHumidity)
                    && (0 ... 300).contains(windSpeed) && (0 ... 400).contains(windGusts) && (0 ... 200).contains(precipitation)
                    && (0 ... 100).contains(cloudCover)
            })
        }
    }

    @Test func theArchiveGivesTheHourlyWeatherForADayLongAgo() async throws {
        try await withTestContainer {
            Container.weatherHistoryTransport.useProduction()
            Container.RESTServiceURLSessionTransport.useProduction()
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.weatherHistoryService.useProduction()
            // 2026-06-01T00:00Z.
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_780_272_000), duration: 24 * 3_600)
            let expectedHours = 24
            let sut = Container.weatherHistoryService()

            let actual = try await sut.hourlyWeather(
                at: Coordinate(latitude: 39.74, longitude: -104.99),
                in: interval,
                from: .archive
            ).execute()

            #expect(actual.count == expectedHours)
            #expect(actual.allSatisfy { (950 ... 1_060).contains($0.pressure.converted(to: .hectopascals).value) })
            #expect(actual.allSatisfy { reading in
                guard let conditions = reading.conditions,
                      let temperature = conditions.temperature?.converted(to: .celsius).value,
                      let dewPoint = conditions.dewPoint?.converted(to: .celsius).value,
                      let apparentTemperature = conditions.apparentTemperature?.converted(to: .celsius).value,
                      let relativeHumidity = conditions.relativeHumidity,
                      let windSpeed = conditions.windSpeed?.converted(to: .kilometersPerHour).value,
                      let windGusts = conditions.windGusts?.converted(to: .kilometersPerHour).value,
                      let precipitation = conditions.precipitation?.converted(to: .millimeters).value,
                      let cloudCover = conditions.cloudCover
                else { return false }
                return (-60 ... 50).contains(temperature) && (-80 ... 40).contains(dewPoint) && dewPoint <= temperature + 0.5
                    && (-70 ... 60).contains(apparentTemperature) && (0 ... 100).contains(relativeHumidity)
                    && (0 ... 300).contains(windSpeed) && (0 ... 400).contains(windGusts) && (0 ... 200).contains(precipitation)
                    && (0 ... 100).contains(cloudCover)
            })
        }
    }

    // The forecast for the week ahead: an hour at a time from the hour now holds, at least six days
    // of it, each hour with its pressure and the rest of its weather as the suite checks them.
    @Test func theForecastGivesTheSeaLevelPressureForEachHourAhead() async throws {
        try await withTestContainer {
            Container.weatherHistoryTransport.useProduction()
            Container.RESTServiceURLSessionTransport.useProduction()
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.weatherForecastService.useProduction()
            let now = Date()
            let firstHour = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 3_600).rounded(.down) * 3_600)
            let leastHours = 6 * 24
            let sut = Container.weatherForecastService()

            let actual = try await sut.hourlyForecast(at: Coordinate(latitude: 39.74, longitude: -104.99), from: now).execute().readings

            #expect(actual.count >= leastHours)
            #expect(actual.first?.timestamp == firstHour)
            #expect(zip(actual, actual.dropFirst()).allSatisfy { $1.timestamp.timeIntervalSince($0.timestamp) == 3_600 })
            #expect(actual.allSatisfy { (950 ... 1_060).contains($0.pressure.converted(to: .hectopascals).value) })
            #expect(actual.allSatisfy { reading in
                guard let conditions = reading.conditions,
                      let temperature = conditions.temperature?.converted(to: .celsius).value,
                      let dewPoint = conditions.dewPoint?.converted(to: .celsius).value,
                      let apparentTemperature = conditions.apparentTemperature?.converted(to: .celsius).value,
                      let relativeHumidity = conditions.relativeHumidity,
                      let windSpeed = conditions.windSpeed?.converted(to: .kilometersPerHour).value,
                      let windGusts = conditions.windGusts?.converted(to: .kilometersPerHour).value,
                      let precipitation = conditions.precipitation?.converted(to: .millimeters).value,
                      let cloudCover = conditions.cloudCover
                else { return false }
                return (-60 ... 50).contains(temperature) && (-80 ... 40).contains(dewPoint) && dewPoint <= temperature + 0.5
                    && (-70 ... 60).contains(apparentTemperature) && (0 ... 100).contains(relativeHumidity)
                    && (0 ... 300).contains(windSpeed) && (0 ... 400).contains(windGusts) && (0 ... 200).contains(precipitation)
                    && (0 ... 100).contains(cloudCover)
            })
            #expect(actual.allSatisfy { $0.source == .forecast })
            // Denver's ground stands about 1,600 m up, which the answer's elevation gives in metres.
            #expect(actual.allSatisfy { reading in
                reading.elevation.map { (1_400 ... 1_800).contains($0.converted(to: .meters).value) } ?? false
            })
        }
    }
}
