import Afluent
import AfluentTesting
import BarometerService
import Clocks
import ConcurrencyExtras
import DependencyInjection
import Foundation
import HealthService
import HistoryBackfill
import KeySharing
import LocationService
import MigraineLog
import MigraineLogging
import MigraineRiskService
import Mockable
import PressureHistory
import PressureUnits
import SwiftUI
import Testing
import ViewInspector
@testable import HomeFeature

// The barometer's readings end before their first, as they do on a device with no barometer or
// with motion access off; the weather source's go on. See HomeViewTests.swift for the gates. Where
// the screen's answer has no gate of its own, the test polls the inspection with
// `wait(until:timeout:)`.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HomeViewBarometerOffTests {
    // 2026-12-15T15:00Z: Denver's sea-level pressure, 1018 hPa (30.06 inHg); the wall clock reads
    // 15:20.
    @Test(arguments: [
        (BarometerError.notAuthorized, "Your phone's barometer reading isn't available: Motion access is off."),
        (.unavailable, "Your phone's barometer reading isn't available: this device has no barometer.")
    ])
    func withTheBarometerOffTheHistorysWeatherReadingIsTheFigureWithALineSayingWhy(error: BarometerError, expectedLine: String) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let hour = Date(timeIntervalSince1970: 1_797_346_800)
                let now = hour.addingTimeInterval(20 * 60)
                let weather = PressureReading(pressure: Measurement(value: 1_018, unit: .hectopascals), timestamp: hour, source: .weather)
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { [weather] }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                Container.locationService.register { MockLocationService() }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                let wallClock = MockWallClock()
                given(wallClock).now.willReturn(now)
                Container.migraineLogClock.register { wallClock }
                Container.homeClock.register { AnyClock(TestClock()) }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let expectedLabel = "Air pressure 30.06 inches of mercury, updated 3:00\u{202F}PM"
                let expectedSpan = DateInterval(start: now.addingTimeInterval(-25 * 3_600), end: now)
                let sut = HomeView()
                let inspection = sut.inspection
                var actualLabel: String?
                var actualLine: String?

                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    let continuation = try await started.execute()

                    continuation.finish(throwing: error)

                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedLine) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualLabel = try view.find(viewWithAccessibilityIdentifier: "pressure").accessibilityLabel().string()
                        actualLine = try view.find(viewWithAccessibilityIdentifier: "localPressure").accessibilityLabel().string()
                    }
                }

                #expect(actualLabel == expectedLabel)
                #expect(actualLine == expectedLine)
                verify(historyStore).readings(in: .value(expectedSpan)).called(.once)
            }
        }
    }

    // The history holds no weather reading, so the screen says motion access is off; then the fill
    // stores 15:00's.
    @Test func aWeatherReadingTheFillStoresAfterTheBarometerEndedBecomesTheFigure() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let hour = Date(timeIntervalSince1970: 1_797_346_800)
                let weather = PressureReading(pressure: Measurement(value: 1_018, unit: .hectopascals), timestamp: hour, source: .weather)
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { [PressureReading]() }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                Container.locationService.register { MockLocationService() }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                let wallClock = MockWallClock()
                given(wallClock).now.willReturn(hour.addingTimeInterval(20 * 60))
                Container.migraineLogClock.register { wallClock }
                Container.homeClock.register { AnyClock(TestClock()) }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let expectedLabel = "Air pressure 30.06 inches of mercury, updated 3:00\u{202F}PM"
                let expectedLine = "Your phone's barometer reading isn't available: Motion access is off."
                let sut = HomeView()
                let inspection = sut.inspection
                var actualLabel: String?
                var actualLine: String?

                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    let continuation = try await started.execute()
                    continuation.finish(throwing: .notAuthorized)
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "Motion access is off") }) != nil,
                        timeout: .seconds(5)
                    )

                    Container.storedWeatherReadings().send([weather])

                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedLine) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualLabel = try view.find(viewWithAccessibilityIdentifier: "pressure").accessibilityLabel().string()
                        actualLine = try view.find(viewWithAccessibilityIdentifier: "localPressure").accessibilityLabel().string()
                    }
                }

                #expect(actualLabel == expectedLabel)
                #expect(actualLine == expectedLine)
            }
        }
    }
}
