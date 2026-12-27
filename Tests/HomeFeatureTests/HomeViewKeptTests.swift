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
import LocationService
import MigraineLog
import MigraineLogging
import MigrainePrediction
import MigraineRiskService
import Mockable
import PressureHistory
import PressureUnits
import SwiftUI
import Synchronization
import Testing
import ViewInspector
import WeatherHistory
@testable import HomeFeature

// What the home screen keeps between its appearances (HomeModel): the tab bar makes the screen again
// each time, and the risks and the forecast show at once from what the last one kept. The barometer
// never yields a reading. Where the screen's answer has no gate of its own, the test polls the
// inspection with `wait(until:timeout:)`. See HomeViewTests.swift for withMainSerialExecutor.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HomeViewKeptTests {
    // The second screen's risk service hasn't answered yet: the risk the first showed shows at once,
    // "Updating…" only once two seconds pass on the home clock, and it goes when the answer comes.
    @Test func aScreenMadeAgainShowsTheLastRiskAtOnceAndSaysItIsUpdatingOnlyPastTwoSeconds() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { _ in })
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { MockWallClock() }
                let testClock = TestClock()
                Container.homeClock.register { AnyClock(testClock) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewKeptTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let secondAsked = SingleValueSubject<AsyncStream<RiskAssessments<PainKind.Category>>.Continuation>()
                let riskService = MockMigraineRiskService()
                given(riskService)
                    .risks().willProduce {
                        AsyncStream { continuation in
                            continuation.yield(.assessed([PainKind.migraine.category: .insufficientData(.migraines(remaining: 3))]))
                            continuation.finish()
                        }
                    }
                    .risks().willProduce {
                        AsyncStream { continuation in try? secondAsked.send(continuation) }
                    }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.announcementService.useProduction()
                let risk = "Log 3 more migraines and Headfront will start estimating your risk."
                let newRisk = "Log 2 more migraines and Headfront will start estimating your risk."
                let updating = "Updating…"
                var actualAtOnce: String?
                var actualUpdatingBefore = true
                var actualUpdatingAt: String?
                var actualUpdatingAfter = true

                let first = HomeView()
                let firstInspection = first.inspection
                try await ViewHosting.host(first.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await firstInspection.inspect { view in _ = try view.find(text: risk) }) != nil,
                        timeout: .seconds(5)
                    )
                }
                let sut = HomeView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await sut.inspection.inspect { view in
                        actualAtOnce = try view.find(text: risk).string()
                    }
                    let continuation = try await secondAsked.execute()
                    try await wait(until: (try? await testClock.checkSuspension()) == nil, timeout: .seconds(5))
                    await testClock.advance(by: .milliseconds(1_999))
                    try await inspection.inspect { view in
                        actualUpdatingBefore = (try? view.find(text: updating)) != nil
                    }
                    await testClock.advance(by: .milliseconds(1))
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: updating) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await inspection.inspect { view in
                        actualUpdatingAt = try view.find(viewWithAccessibilityIdentifier: "riskUpdating").find(ViewType.Text.self).string()
                    }
                    continuation.yield(.assessed([PainKind.migraine.category: .insufficientData(.migraines(remaining: 2))]))
                    continuation.finish()
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: newRisk) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await inspection.inspect { view in
                        actualUpdatingAfter = (try? view.find(text: updating)) != nil
                    }
                }

                #expect(actualAtOnce == risk)
                #expect(!actualUpdatingBefore)
                #expect(actualUpdatingAt == updating)
                #expect(!actualUpdatingAfter)
            }
        }
    }

    // The service answers at once when nothing changed, as the risk service keeps its last answer, so
    // no line about updating ever shows: once the second screen has asked for the risk, nothing waits
    // on the clock, and ten seconds on it bring no line.
    @Test func aRiskThatComesWithinTwoSecondsShowsNoUpdatingLine() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { _ in })
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { MockWallClock() }
                let testClock = TestClock()
                Container.homeClock.register { AnyClock(testClock) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewKeptTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let risksAsked = Mutex(0)
                let secondAsked = SingleValueSubject<Void>()
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce {
                    if risksAsked.withLock({ count in
                        count += 1
                        return count
                    }) == 2 {
                        try? secondAsked.send()
                    }
                    return AsyncStream { continuation in
                        continuation.yield(.assessed([PainKind.migraine.category: .insufficientData(.migraines(remaining: 3))]))
                        continuation.finish()
                    }
                }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.announcementService.useProduction()
                let risk = "Log 3 more migraines and Headfront will start estimating your risk."
                var actualSleeping = true
                var actualShowsUpdating = true

                let first = HomeView()
                let firstInspection = first.inspection
                try await ViewHosting.host(first.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await firstInspection.inspect { view in _ = try view.find(text: risk) }) != nil,
                        timeout: .seconds(5)
                    )
                }
                let sut = HomeView()
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await secondAsked.execute()
                    actualSleeping = (try? await testClock.checkSuspension()) == nil
                    await testClock.advance(by: .seconds(10))
                    try await sut.inspection.inspect { view in
                        actualShowsUpdating = (try? view.find(text: "Updating…")) != nil
                    }
                }

                #expect(!actualSleeping)
                #expect(!actualShowsUpdating)
            }
        }
    }

    // The forecast read for the newest weather reading is kept with it: a screen made again for the
    // same reading shows it without reading it again, and a newer reading reads it once more.
    @Test func theForecastIsReadOncePerWeatherReadingAcrossScreens() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let hour = Date(timeIntervalSince1970: 1_797_346_800)
                let place = BarometerService::Coordinate(latitude: 39.74, longitude: -104.99)
                let weather = PressureReading(
                    pressure: Measurement(value: 1_018, unit: .hectopascals),
                    timestamp: hour,
                    source: .weather,
                    location: place
                )
                let newer = PressureReading(
                    pressure: Measurement(value: 1_017, unit: .hectopascals),
                    timestamp: hour + 3_600,
                    source: .weather,
                    location: place
                )
                let forecast = WeatherForecast(readings: [(1, 1_016.0), (20, 1_011.2), (24, 1_013.0)].map { offset, pressure in
                    PressureReading(
                        pressure: Measurement(value: pressure, unit: .hectopascals),
                        timestamp: hour + Double(offset) * 3_600,
                        source: .forecast,
                        location: place
                    )
                })
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { forecast }.eraseToAnyUnitOfWork()
                }
                // Each screen's barometer says it started, once the screen follows the fill's feed.
                let (starts, started) = AsyncStream.makeStream(of: Void.self)
                let barometerService = MockBarometerService()
                given(barometerService).readings().willProduce { PressureReadings { _ in started.yield() } }
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { [PressureReading]() }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { forecastService }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                let wallClock = MockWallClock()
                given(wallClock).now.willReturn(hour + 3_900)
                Container.migraineLogClock.register { wallClock }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewKeptTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let model = Container.homeModel()
                var actualShown: [Bool] = []

                // Each screen is left only once the forecast for the reading it was sent is kept, so
                // the next starts after its read ended, whether or not the last screen's tasks still
                // run.
                for latest in [weather, weather, newer] {
                    // A feed for each screen: ViewHosting takes a screen away before SwiftUI cancels
                    // its tasks, so on one feed the last screen now and then still heard the next
                    // one's reading and read its forecast too.
                    let feed = StoredWeatherReadings()
                    Container.storedWeatherReadings.register { feed }
                    Container.announcementService.useProduction()
                    let sut = HomeView()
                    let inspection = sut.inspection
                    try await ViewHosting.host(
                        sut
                            .environment(\.locale, Locale(identifier: "en_US"))
                            .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                    ) {
                        for await _ in starts { break }
                        feed.send([latest])
                        let read = await (try? wait(until: await model.holdsForecast(for: latest), timeout: .seconds(5))) != nil
                        let shown = await (try? wait(
                            until: (try? await inspection.inspect { view in
                                _ = try view.find(viewWithAccessibilityIdentifier: "pressureOutlook")
                            }) != nil,
                            timeout: .seconds(5)
                        )) != nil
                        actualShown.append(read && shown)
                    }
                }

                #expect(actualShown == [true, true, true])
                verify(forecastService).hourlyForecast(at: .value(place), from: .value(hour)).called(.once)
                verify(forecastService).hourlyForecast(at: .value(place), from: .value(hour + 3_600)).called(.once)
            }
        }
    }

    // Two screens up at once, as when the tab bar makes the screen again while the last one's tasks
    // still run, both get the fill's reading: the second shares the read the first started rather
    // than asking for the forecast again.
    @Test func twoScreensShowingTheSameWeatherReadingShareOneForecastRead() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let hour = Date(timeIntervalSince1970: 1_797_346_800)
                let place = BarometerService::Coordinate(latitude: 39.74, longitude: -104.99)
                let weather = PressureReading(
                    pressure: Measurement(value: 1_018, unit: .hectopascals),
                    timestamp: hour,
                    source: .weather,
                    location: place
                )
                let forecast = WeatherForecast(readings: [(1, 1_016.0), (20, 1_011.2), (24, 1_013.0)].map { offset, pressure in
                    PressureReading(
                        pressure: Measurement(value: pressure, unit: .hectopascals),
                        timestamp: hour + Double(offset) * 3_600,
                        source: .forecast,
                        location: place
                    )
                })
                // The forecast answers only once the test lets it, after both screens show the reading.
                let (asks, asked) = AsyncStream.makeStream(of: Void.self)
                let answer = SingleValueSubject<Void>()
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    asked.yield()
                    return DeferredTask {
                        try await answer.execute()
                        return forecast
                    }
                    .eraseToAnyUnitOfWork()
                }
                // Each screen's barometer says it started, once the screen follows the fill's feed.
                let (starts, started) = AsyncStream.makeStream(of: Void.self)
                let barometerService = MockBarometerService()
                given(barometerService).readings().willProduce { PressureReadings { _ in started.yield() } }
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { [PressureReading]() }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { forecastService }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                let wallClock = MockWallClock()
                given(wallClock).now.willReturn(hour + 3_900)
                Container.migraineLogClock.register { wallClock }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewKeptTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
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
                let timeZone = try #require(TimeZone(identifier: "UTC"))
                let first = HomeView()
                let firstInspection = first.inspection
                let second = HomeView()
                let secondInspection = second.inspection
                var actualShown: [Bool] = []

                try await ViewHosting.host(
                    first.environment(\.locale, Locale(identifier: "en_US")).environment(\.timeZone, timeZone),
                    function: "first"
                ) {
                    try await ViewHosting.host(
                        second.environment(\.locale, Locale(identifier: "en_US")).environment(\.timeZone, timeZone),
                        function: "second"
                    ) {
                        var screensStarted = 0
                        for await _ in starts {
                            screensStarted += 1
                            if screensStarted == 2 { break }
                        }
                        Container.storedWeatherReadings().send([weather])
                        for await _ in asks { break }
                        for inspection in [firstInspection, secondInspection] {
                            try await wait(
                                until: (try? await inspection.inspect { view in _ = try view.find(text: "30.06") }) != nil,
                                timeout: .seconds(5)
                            )
                        }
                        try answer.send()
                        for inspection in [firstInspection, secondInspection] {
                            let shown = await (try? wait(
                                until: (try? await inspection.inspect { view in
                                    _ = try view.find(viewWithAccessibilityIdentifier: "pressureOutlook")
                                }) != nil,
                                timeout: .seconds(5)
                            )) != nil
                            actualShown.append(shown)
                        }
                    }
                }

                #expect(actualShown == [true, true])
                verify(forecastService).hourlyForecast(at: .value(place), from: .value(hour)).called(.once)
            }
        }
    }
}
