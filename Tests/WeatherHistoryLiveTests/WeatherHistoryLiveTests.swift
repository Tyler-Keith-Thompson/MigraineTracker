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
// value of the station's kind would fall outside the range checked.
@Suite(.timeLimit(.minutes(1)))
struct WeatherHistoryLiveTests {
    @Test func theForecastGivesAnHourlySeaLevelPressureForEachOfTheLastTwoDays() async throws {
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

            let actual = try await sut.hourlySeaLevelPressure(
                at: Coordinate(latitude: 39.74, longitude: -104.99),
                in: interval,
                from: .forecast
            ).execute()

            #expect(actual.count == expectedHours)
            #expect(actual.allSatisfy { (950 ... 1_060).contains($0.pressure.converted(to: .hectopascals).value) })
            #expect(actual.allSatisfy { $0.source == .weather })
        }
    }

    // The first fill goes back 90 days, and asks the forecast for all of them.
    @Test func theForecastGivesAnHourlySeaLevelPressureForTheDayNinetyDaysAgo() async throws {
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

            let actual = try await sut.hourlySeaLevelPressure(
                at: Coordinate(latitude: 39.74, longitude: -104.99),
                in: interval,
                from: .forecast
            ).execute()

            #expect(actual.count == expectedHours)
            #expect(actual.allSatisfy { (950 ... 1_060).contains($0.pressure.converted(to: .hectopascals).value) })
        }
    }

    @Test func theArchiveGivesAnHourlySeaLevelPressureForADayLongAgo() async throws {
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

            let actual = try await sut.hourlySeaLevelPressure(
                at: Coordinate(latitude: 39.74, longitude: -104.99),
                in: interval,
                from: .archive
            ).execute()

            #expect(actual.count == expectedHours)
            #expect(actual.allSatisfy { (950 ... 1_060).contains($0.pressure.converted(to: .hectopascals).value) })
        }
    }
}
