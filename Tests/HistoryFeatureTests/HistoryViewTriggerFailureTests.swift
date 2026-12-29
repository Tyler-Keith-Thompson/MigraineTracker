import Afluent
import AfluentTesting
import AirQualityHistory
import Announcements
import BarometerService
import Clocks
import ConcurrencyExtras
import DependencyInjection
import Foundation
import HealthService
import MigraineLog
import MigraineLogging
import Mockable
import PressureHistory
import PressureUnits
import SwiftUI
import Synchronization
import Testing
import ViewInspector
import WeatherHistory
@testable import AllWeatherChart
@testable import HistoryFeature

// An entry whose toggles can't be opened from "Your log", as the log can't be read or no longer holds
// it, on screen and to VoiceOver. See HistoryViewTriggerTests.swift for how the screen is set up.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HistoryViewTriggerFailureTests {
    @Test func anEntryThatCantBeReadSaysSoInItsRowUntilThePersonTriesAgain() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
                let stored = LockIsolated([entry])
                let isReadable = LockIsolated(true)
                let migraineLog = MockMigraineLogStore()
                given(migraineLog).entries(in: .any).willProduce { _ in
                    DeferredTask {
                        guard isReadable.value else { throw MigraineLogError.cannotFetch }
                        return stored.value
                    }.eraseToAnyUnitOfWork()
                }
                Container.migraineLogStore.register { migraineLog }
                // Health is a copy the screen never waits for: it says the person was asked, and takes every write.
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                    .delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.historyClock.register { AnyClock(TestClock()) }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.airQualityForecastService.register { MockAirQualityForecastService() }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                Container.barometerService.register { barometerService }
                // Migraine, the kind "Add a migraine here" adds.
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
                let addLabel = "Add what came before the migraine of Tuesday, December 15, 2026 at 3:42\u{202F}PM"
                let expected = "What came before that migraine couldn't be opened. Try again."
                var actual: String?
                var rowStillShows = false
                var failureOnceOpen = true

                let sut = HistoryView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(viewWithAccessibilityLabel: addLabel)
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    isReadable.setValue(false)
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityLabel: addLabel).button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "entryTriggersFailure")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actual = try view.find(viewWithAccessibilityIdentifier: "entryTriggersFailure").find(ViewType.Text.self).string()
                        rowStillShows = (try? view.find(viewWithAccessibilityLabel: addLabel)) != nil
                    }
                    isReadable.setValue(true)
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityLabel: addLabel).button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Poor sleep") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        failureOnceOpen = (try? view.find(viewWithAccessibilityIdentifier: "entryTriggersFailure")) != nil
                    }
                }

                #expect(actual == expected)
                #expect(rowStillShows)
                #expect(!failureOnceOpen)
                verify(announcements).announce(.value(expected)).called(.once)
            }
        }
    }

    @Test func anEntryTheLogNoLongerHoldsSaysSoOverTheLog() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
                let stored = LockIsolated([entry])
                let isReadable = LockIsolated(true)
                let migraineLog = MockMigraineLogStore()
                given(migraineLog).entries(in: .any).willProduce { _ in
                    DeferredTask {
                        guard isReadable.value else { throw MigraineLogError.cannotFetch }
                        return stored.value
                    }.eraseToAnyUnitOfWork()
                }
                Container.migraineLogStore.register { migraineLog }
                // Health is a copy the screen never waits for: it says the person was asked, and takes every write.
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                    .delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.historyClock.register { AnyClock(TestClock()) }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.airQualityForecastService.register { MockAirQualityForecastService() }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                Container.barometerService.register { barometerService }
                // Migraine, the kind "Add a migraine here" adds.
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
                let addLabel = "Add what came before the migraine of Tuesday, December 15, 2026 at 3:42\u{202F}PM"
                let expected = "That migraine is no longer in your log."
                var actual: String?
                var rowStillShows = true

                let sut = HistoryView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(viewWithAccessibilityLabel: addLabel)
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    stored.setValue([])
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityLabel: addLabel).button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "entryTriggersFailure")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actual = try view.find(viewWithAccessibilityIdentifier: "entryTriggersFailure").find(ViewType.Text.self).string()
                        rowStillShows = (try? view.find(viewWithAccessibilityLabel: addLabel)) != nil
                    }
                }

                #expect(actual == expected)
                #expect(!rowStillShows)
                verify(announcements).announce(.value(expected)).called(.once)
            }
        }
    }
}
