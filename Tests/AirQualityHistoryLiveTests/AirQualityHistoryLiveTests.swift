import Afluent
import AirQualityHistory
import BarometerService
import DependencyInjection
import Foundation
import Logging
import RESTServiceURLSession
import Testing

// Reaches the real Open-Meteo air quality API over the network (LIVE_TESTS: `just live-test`, never
// `just test`). It needs no credential. Denver, where the source models every pollutant and no
// pollen, and Berlin, where it models the pollen too. Every hour must come with every pollutant,
// each within what the air reaches in the units the source names, so a value in other units, or a
// variable dropped, fails.
@Suite(.timeLimit(.minutes(1)))
struct AirQualityHistoryLiveTests {
    @Test func theAirQualityIsGivenForEachOfTheLastTwoDaysWithoutPollenInTheUS() async throws {
        try await withTestContainer {
            Container.airQualityHistoryTransport.useProduction()
            Container.RESTServiceURLSessionTransport.useProduction()
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.airQualityHistoryService.useProduction()
            let now = Date()
            let end = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 3_600).rounded(.down) * 3_600)
            let interval = DateInterval(start: end.addingTimeInterval(-48 * 3_600), end: end)
            let expectedHours = 48
            let sut = Container.airQualityHistoryService()

            let actual = try await sut.hourlyAirQuality(at: Coordinate(latitude: 39.74, longitude: -104.99), in: interval).execute()

            #expect(actual.count == expectedHours)
            #expect(actual.allSatisfy { reading in
                guard let pm25 = reading.airQuality.pm25, let pm10 = reading.airQuality.pm10, let ozone = reading.airQuality.ozone,
                      let nitrogenDioxide = reading.airQuality.nitrogenDioxide, let index = reading.airQuality.usAirQualityIndex
                else { return false }
                return (0 ... 1_000).contains(pm25) && (pm25 ... 2_000).contains(pm10) && (0 ... 800).contains(ozone)
                    && (0 ... 1_000).contains(nitrogenDioxide) && (0 ... 500).contains(index)
            })
            #expect(actual.allSatisfy { $0.airQuality.birchPollen == nil && $0.airQuality.ragweedPollen == nil })
        }
    }

    // The first fill goes back 90 days, and asks for all of them.
    @Test func theAirQualityIsGivenForTheDayNinetyDaysAgoWithPollenInEurope() async throws {
        try await withTestContainer {
            Container.airQualityHistoryTransport.useProduction()
            Container.RESTServiceURLSessionTransport.useProduction()
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.airQualityHistoryService.useProduction()
            let now = Date()
            let end = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 3_600).rounded(.down) * 3_600)
            let interval = DateInterval(start: end.addingTimeInterval(-90 * 86_400), duration: 24 * 3_600)
            let expectedHours = 24
            let sut = Container.airQualityHistoryService()

            let actual = try await sut.hourlyAirQuality(at: Coordinate(latitude: 52.52, longitude: 13.41), in: interval).execute()

            #expect(actual.count == expectedHours)
            #expect(actual.allSatisfy { reading in
                guard let pm25 = reading.airQuality.pm25, let index = reading.airQuality.usAirQualityIndex,
                      let birch = reading.airQuality.birchPollen, let grass = reading.airQuality.grassPollen
                else { return false }
                return (0 ... 1_000).contains(pm25) && (0 ... 500).contains(index) && (0 ... 100_000).contains(birch)
                    && (0 ... 100_000).contains(grass)
            })
        }
    }
}
