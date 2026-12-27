import Afluent
import AfluentTesting
import Announcements
import BarometerService
import Clocks
import ConcurrencyExtras
import DependencyInjection
import Foundation
import HealthService
import HistoryBackfill
import Hunches
import KeySharing
import LocalNotificationsModule
import LocationService
import MigraineLog
import MigraineLogging
import MigrainePrediction
import MigraineRiskService
import Mockable
import PressureHistory
import PressureUnits
import SwiftUI
import Testing
import ViewInspector
import WeatherHistory
@testable import HomeFeature

// Home in a regular width (a full-screen iPad, a large iPhone held sideways): the day's curve with
// its words under the reading, and the risk and the details in cards, the details open without a
// tap. The weather's history falls from 1020 hPa a day before to 1013.25 hPa at 3:42 PM on Dec 15,
// and the forecast falls on to 1006.45 hPa, 29.72 inHg, at 3:42 AM. Times are UTC, in en_US, with the
// narrow no-break space Foundation puts before AM and PM. See HomeViewTests.swift for
// withMainSerialExecutor.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HomeViewRegularWidthTests {
    @Test func inARegularWidthTheDetailsShowWithoutATapInACardBesideTheRisksCard() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_320)
                let place = BarometerService::Coordinate(latitude: 39.74, longitude: -104.99)
                let history = [
                    PressureReading(
                        pressure: Measurement(value: 1_020.0, unit: .hectopascals),
                        timestamp: now.addingTimeInterval(-24 * 3_600),
                        source: .weather
                    ),
                    PressureReading(
                        pressure: Measurement(value: 1_015.0, unit: .hectopascals),
                        timestamp: now.addingTimeInterval(-3 * 3_600),
                        source: .weather
                    ),
                    PressureReading(pressure: Measurement(value: 1_013.25, unit: .hectopascals), timestamp: now, source: .weather, location: place)
                ]
                // 6.8 hPa, 0.20 inHg, below the newest reading by 3:42 AM the next day.
                let forecast = WeatherForecast(readings: [(1, 1_012.0), (12, 1_006.45), (24, 1_008.0)].map { offset, pressure in
                    PressureReading(
                        pressure: Measurement(value: pressure, unit: .hectopascals),
                        timestamp: now.addingTimeInterval(Double(offset) * 3_600),
                        source: .forecast,
                        location: place
                    )
                })
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { forecast }.eraseToAnyUnitOfWork()
                }
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { history }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { forecastService }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                let wallClock = MockWallClock()
                given(wallClock).now.willReturn(now.addingTimeInterval(60))
                Container.migraineLogClock.register { wallClock }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewRegularWidthTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce {
                    AsyncStream { continuation in
                        continuation.yield(.assessed([
                            PainKind.migraine.category: .risk(MigraineRisk(
                                probability: 0.9,
                                median: 0.9,
                                interval: 0.9 ... 0.9,
                                usualProbability: 0.4,
                                migrainesLogged: 9
                            )),
                            PainKind.headache.category: .risk(MigraineRisk(
                                probability: 0.6,
                                median: 0.6,
                                interval: 0.6 ... 0.6,
                                usualProbability: 0.4,
                                migrainesLogged: 7
                            ))
                        ]))
                        continuation.finish()
                    }
                }
                given(riskService).notificationPermission().willProduce { DeferredTask { NotificationPermission.denied }.eraseToAnyUnitOfWork() }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let expectedDayChange = "Pressure -0.20 inHg in 24 hours"
                let expectedCertainty = "How sure: strong pattern, from 9 migraines."
                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                var actualDayChange: String?
                var actualShowsDetailsButton = true
                var actualShowsRiskCard = false
                var actualShowsCertainty = false
                var actualShowsOtherKind = false

                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                        .environment(\.horizontalSizeClass, .regular)
                ) {
                    // An iPad's barometer readings end before their first: it has none.
                    let continuation = try await started.execute()
                    continuation.finish(throwing: .unavailable)
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "pressureDayChange")
                            _ = try view.find(text: "Moderate headache risk")
                        }) != nil,
                        timeout: .seconds(5)
                    )

                    try await sut.inspection.inspect { view in
                        let details = try view.find(viewWithAccessibilityIdentifier: "homeDetailsCard")
                        actualDayChange = try details.find(viewWithAccessibilityIdentifier: "pressureDayChange").accessibilityLabel().string()
                        actualShowsOtherKind = (try? details.find(text: "Moderate headache risk")) != nil
                        actualShowsDetailsButton = (try? view.find(viewWithAccessibilityIdentifier: "homeDetails")) != nil
                        let risk = try view.find(viewWithAccessibilityIdentifier: "homeRiskCard")
                        actualShowsRiskCard = true
                        actualShowsCertainty = (try? risk.find(text: expectedCertainty)) != nil
                    }
                }

                #expect(actualDayChange == expectedDayChange)
                #expect(actualShowsOtherKind)
                #expect(!actualShowsDetailsButton)
                #expect(actualShowsRiskCard)
                #expect(actualShowsCertainty)
            }
        }
    }

    @Test func inARegularWidthTheCurveNamesItsStartNowAndTheForecastsLow() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_320)
                let place = BarometerService::Coordinate(latitude: 39.74, longitude: -104.99)
                let history = [
                    PressureReading(
                        pressure: Measurement(value: 1_020.0, unit: .hectopascals),
                        timestamp: now.addingTimeInterval(-24 * 3_600),
                        source: .weather
                    ),
                    PressureReading(
                        pressure: Measurement(value: 1_015.0, unit: .hectopascals),
                        timestamp: now.addingTimeInterval(-3 * 3_600),
                        source: .weather
                    ),
                    PressureReading(pressure: Measurement(value: 1_013.25, unit: .hectopascals), timestamp: now, source: .weather, location: place)
                ]
                // 6.8 hPa, 0.20 inHg, below the newest reading by 3:42 AM the next day.
                let forecast = WeatherForecast(readings: [(1, 1_012.0), (12, 1_006.45), (24, 1_008.0)].map { offset, pressure in
                    PressureReading(
                        pressure: Measurement(value: pressure, unit: .hectopascals),
                        timestamp: now.addingTimeInterval(Double(offset) * 3_600),
                        source: .forecast,
                        location: place
                    )
                })
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { forecast }.eraseToAnyUnitOfWork()
                }
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { history }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { forecastService }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                let wallClock = MockWallClock()
                given(wallClock).now.willReturn(now.addingTimeInterval(60))
                Container.migraineLogClock.register { wallClock }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewRegularWidthTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce {
                    AsyncStream { continuation in
                        continuation.yield(.assessed([
                            PainKind.migraine.category: .risk(MigraineRisk(
                                probability: 0.9,
                                median: 0.9,
                                interval: 0.9 ... 0.9,
                                usualProbability: 0.4,
                                migrainesLogged: 9
                            )),
                            PainKind.headache.category: .risk(MigraineRisk(
                                probability: 0.6,
                                median: 0.6,
                                interval: 0.6 ... 0.6,
                                usualProbability: 0.4,
                                migrainesLogged: 7
                            ))
                        ]))
                        continuation.finish()
                    }
                }
                given(riskService).notificationPermission().willProduce { DeferredTask { NotificationPermission.denied }.eraseToAnyUnitOfWork() }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let expectedStart = "Mon 3:42\u{202F}PM"
                let expectedNow = "Now"
                let expectedLow = "Low 29.72 inHg at 3:42\u{202F}AM"
                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                var actualStart: String?
                var actualNow: String?
                var actualLow: String?

                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                        .environment(\.horizontalSizeClass, .regular)
                ) {
                    // An iPad's barometer readings end before their first: it has none.
                    let continuation = try await started.execute()
                    continuation.finish(throwing: .unavailable)
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "pressureOutlook")
                        }) != nil,
                        timeout: .seconds(5)
                    )

                    try await sut.inspection.inspect { view in
                        let curve = try view.find(viewWithAccessibilityIdentifier: "pressureCurve")
                        actualStart = try curve.find(text: expectedStart).string()
                        actualNow = try curve.find(text: expectedNow).string()
                        actualLow = try curve.find(text: expectedLow).string()
                    }
                }

                #expect(actualStart == expectedStart)
                #expect(actualNow == expectedNow)
                #expect(actualLow == expectedLow)
            }
        }
    }
}
