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
import MigraineRiskService
import Mockable
import PressureHistory
import PressureUnits
import SwiftUI
import Testing
import ViewInspector
import WeatherHistory
@testable import HomeFeature

// The barometer's readings end before their first, as they do on a device with no barometer or with
// motion access off; the weather source's go on. See HomeViewTests.swift for the gates. Where
// the screen's answer has no gate of its own, the test polls the inspection with
// `wait(until:timeout:)`.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HomeViewBarometerOffTests {
    // 2026-12-15T15:00Z: Denver's sea-level pressure, 1018 hPa (30.06 inHg); the wall clock reads
    // 15:20.
    @Test func withMotionAccessOffTheHistorysWeatherReadingIsTheFigureWithALineSayingWhy() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let hour = Date(timeIntervalSince1970: 1_797_346_800)
                let now = hour.addingTimeInterval(20 * 60)
                let weather = PressureReading(pressure: Measurement(value: 1_018, unit: .hectopascals), timestamp: hour, source: .weather)
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { [weather] }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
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
                let wallClock = MockWallClock()
                given(wallClock).now.willReturn(now)
                Container.migraineLogClock.register { wallClock }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewBarometerOffTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The barometer's line and the other kinds' risks are in the details, opened here.
                Container.homeModel().showsDetails = true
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
                let expectedLine = "Your phone's barometer reading isn't available: Motion access is off."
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

                    continuation.finish(throwing: .notAuthorized)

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

    // A device with no barometer: the real barometer service over an altimeter with none, as
    // CMAltimeter reports there. The weather's figure shows alone, with no line about the barometer,
    // and nothing is recorded.
    @Test func onADeviceWithNoBarometerTheHistorysWeatherReadingIsTheFigureAloneAndNothingIsRecorded() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let hour = Date(timeIntervalSince1970: 1_797_346_800)
                let now = hour.addingTimeInterval(20 * 60)
                let weather = PressureReading(pressure: Measurement(value: 1_018, unit: .hectopascals), timestamp: hour, source: .weather)
                let altimeter = MockAltimeter()
                given(altimeter).isRelativeAltitudeAvailable.willReturn(false)
                Container.barometerAltimeter.register { altimeter }
                let deviceModel = MockDeviceModel()
                given(deviceModel).isIPad.willReturn(false)
                Container.barometerDeviceModel.register { deviceModel }
                Container.barometerService.useProduction()
                // With no barometer reading, the history is read only once the barometer's end is
                // handled, so this gate opening means the screen knows the barometer has ended.
                let historyRead = SingleValueSubject<Void>()
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in
                    try? historyRead.send()
                    return DeferredTask { [weather] }.eraseToAnyUnitOfWork()
                }
                Container.pressureHistoryStore.register { historyStore }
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
                let wallClock = MockWallClock()
                given(wallClock).now.willReturn(now)
                Container.migraineLogClock.register { wallClock }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewBarometerOffTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The barometer's line and the other kinds' risks are in the details, opened here.
                Container.homeModel().showsDetails = true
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
                let expectedLabel = "Air pressure 30.06 inches of mercury, updated 3:00\u{202F}PM"
                let expectedSpan = DateInterval(start: now.addingTimeInterval(-25 * 3_600), end: now)
                let sut = HomeView()
                let inspection = sut.inspection
                var actualLabel: String?
                var actualShowsALine = true

                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    try await historyRead.execute()
                    // The read's answer shows with the end already known, so the figure shows as it
                    // stands after the barometer's end, never before it.
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "30.06") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualLabel = try view.find(viewWithAccessibilityIdentifier: "pressure").accessibilityLabel().string()
                        actualShowsALine = (try? view.find(viewWithAccessibilityIdentifier: "localPressure")) != nil
                    }
                }

                #expect(actualLabel == expectedLabel)
                #expect(!actualShowsALine)
                verify(historyStore).readings(in: .value(expectedSpan)).called(.once)
                verify(historyStore).append(.any).called(.never)
                verify(altimeter).startRelativeAltitudeUpdates(.any).called(.never)
            }
        }
    }

    // An iPad whose hardware has a barometer records it as any device does: the real barometer
    // service, over an altimeter giving 100 kPa (29.53 inHg), shows its line under the weather's
    // figure, named by the device, and the reading it records is marked as the iPad's, so the
    // history can prefer an iPhone's of the same minute.
    @Test func onAnIPadWithABarometerItsReadingShowsAndIsRecordedAsTheIPads() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let hour = Date(timeIntervalSince1970: 1_797_346_800)
                let now = hour.addingTimeInterval(20 * 60)
                let weather = PressureReading(pressure: Measurement(value: 1_018, unit: .hectopascals), timestamp: hour, source: .weather)
                let altimeter = MockAltimeter()
                let updates = MockAltimeterUpdates()
                given(altimeter).isRelativeAltitudeAvailable.willReturn(true)
                given(altimeter).authorizationStatus.willReturn(.authorized)
                given(altimeter).startRelativeAltitudeUpdates(.any).willProduce { handler in
                    handler(.success(AltimeterSample(pressure: 100, timestamp: now)))
                    return updates
                }
                given(updates).stop().willReturn()
                Container.barometerAltimeter.register { altimeter }
                let deviceModel = MockDeviceModel()
                given(deviceModel).isIPad.willReturn(true)
                Container.barometerDeviceModel.register { deviceModel }
                Container.barometerService.useProduction()
                let saved = SingleValueSubject<[PressureReading]>()
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { [weather] }.eraseToAnyUnitOfWork() }
                given(historyStore).append(.any).willProduce { readings in
                    DeferredTask { try? saved.send(readings) }.eraseToAnyUnitOfWork()
                }
                Container.pressureHistoryStore.register { historyStore }
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
                }
                Container.locationService.register { locationService }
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
                let wallClock = MockWallClock()
                given(wallClock).now.willReturn(now)
                Container.migraineLogClock.register { wallClock }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                // The other kinds' risks and the barometer's line are in the details, opened here.
                Container.homeModel().showsDetails = true
                let defaults = try #require(UserDefaults(suiteName: "HomeViewBarometerOffTests.\(UUID().uuidString)"))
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
                let expectedLocal = "Here, by your iPad's barometer: 29.53 inHg"
                let expectedFamilies: [DeviceFamily?] = [.iPad]
                let sut = HomeView()
                let inspection = sut.inspection
                var actualFamilies: [DeviceFamily?] = []
                var actualShowsTheLine = false

                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                        .environment(\.deviceName, "iPad")
                ) {
                    actualFamilies = try await saved.execute().map(\.deviceFamily)
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedLocal) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualShowsTheLine = (try? view.find(text: expectedLocal)) != nil
                    }
                }

                #expect(actualFamilies == expectedFamilies)
                #expect(actualShowsTheLine)
                verify(altimeter).startRelativeAltitudeUpdates(.any).called(.once)
            }
        }
    }

    // A device with no barometer and an empty history: the screen waits for the weather, saying nothing of a barometer,
    // until the fill stores 15:00's, which then shows alone.
    @Test func onADeviceWithNoBarometerAndAnEmptyHistoryTheScreenWaitsForTheWeatherThenShowsItAlone() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let hour = Date(timeIntervalSince1970: 1_797_346_800)
                let weather = PressureReading(pressure: Measurement(value: 1_018, unit: .hectopascals), timestamp: hour, source: .weather)
                let altimeter = MockAltimeter()
                given(altimeter).isRelativeAltitudeAvailable.willReturn(false)
                Container.barometerAltimeter.register { altimeter }
                let deviceModel = MockDeviceModel()
                given(deviceModel).isIPad.willReturn(false)
                Container.barometerDeviceModel.register { deviceModel }
                Container.barometerService.useProduction()
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { [PressureReading]() }.eraseToAnyUnitOfWork() }
                Container.pressureHistoryStore.register { historyStore }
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
                let wallClock = MockWallClock()
                given(wallClock).now.willReturn(hour.addingTimeInterval(20 * 60))
                Container.migraineLogClock.register { wallClock }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewBarometerOffTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The barometer's line and the other kinds' risks are in the details, opened here.
                Container.homeModel().showsDetails = true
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
                let expectedDetail = "The pressure from the weather service shows here shortly."
                let expectedLabel = "Air pressure 30.06 inches of mercury, updated 3:00\u{202F}PM"
                let sut = HomeView()
                let inspection = sut.inspection
                var actualDetail: String?
                var actualWaitingWords: [String] = []
                var actualLabel: String?
                var actualShowsALine = true

                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "Waiting for the weather") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualDetail = try view.find(text: expectedDetail).string()
                        actualWaitingWords = try view.findAll(ViewType.Text.self).map { try $0.string() }
                    }

                    Container.storedWeatherReadings().send([weather])

                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "30.06") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualLabel = try view.find(viewWithAccessibilityIdentifier: "pressure").accessibilityLabel().string()
                        actualShowsALine = (try? view.find(viewWithAccessibilityIdentifier: "localPressure")) != nil
                    }
                }

                #expect(actualDetail == expectedDetail)
                let actualMentionsABarometer = actualWaitingWords.contains { $0.localizedCaseInsensitiveContains("barometer") }
                #expect(!actualMentionsABarometer)
                #expect(actualLabel == expectedLabel)
                #expect(!actualShowsALine)
                verify(historyStore).append(.any).called(.never)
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
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { [PressureReading]() }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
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
                let wallClock = MockWallClock()
                given(wallClock).now.willReturn(hour.addingTimeInterval(20 * 60))
                Container.migraineLogClock.register { wallClock }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewBarometerOffTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The barometer's line and the other kinds' risks are in the details, opened here.
                Container.homeModel().showsDetails = true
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
