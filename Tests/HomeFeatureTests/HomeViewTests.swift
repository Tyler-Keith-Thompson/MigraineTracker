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
import SwiftUI
import Testing
import ViewInspector
import WeatherHistory
@testable import HomeFeature
@testable import PressureUnits

// withMainSerialExecutor swaps a process-wide hook, which races when several test targets share a
// process. Bazel runs one process per target, and the main actor rules out a per-test
// QueueExecutor, so it stays.
//
// Each test steers the readings through the continuation the mocked barometer hands it: the mock's
// sequence sends its continuation through `started` when the screen starts reading, and the test
// yields readings and finishes the sequence through it. A save the mocked store makes sends its
// readings through a gate, so the test knows the screen has shown the reading before it.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HomeViewTests {
    @Test func theScreenSaysItIsReadingBeforeTheFirstReadingArrives() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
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
                Container.migraineLogClock.register { MockWallClock() }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let expectedTitle = "Reading the air pressure"
                let expectedDetail = "It shows here in a moment."

                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let sut = HomeView()
                try await ViewHosting.host(sut) {
                    _ = try await started.execute()

                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: expectedTitle)
                        _ = try view.find(text: expectedDetail)
                    }
                }

                verify(historyStore).append(.any).called(.never)
            }
        }
    }

    @Test func theScreenShowsAReadingInInchesOfMercuryWithItsTime() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let reading = PressureReading(
                    pressure: Measurement(value: 101.325, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_320),
                    source: .barometer
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let saved = SingleValueSubject<[PressureReading]>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { [PressureReading]() }.eraseToAnyUnitOfWork() }
                given(historyStore).append(.any).willProduce { readings in
                    DeferredTask { try saved.send(readings) }.eraseToAnyUnitOfWork()
                }
                Container.barometerService.register { barometerService }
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
                Container.migraineLogClock.register { MockWallClock() }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let expectedPressure = "29.92"
                let expectedUnit = "inHg"
                // The en_US short time puts a narrow no-break space before the AM/PM marker.
                let expectedTime = "Updated 3:42\u{202F}PM"

                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let sut = HomeView()
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    let continuation = try await started.execute()
                    continuation.yield(reading)
                    _ = try await saved.execute()

                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: expectedPressure)
                        _ = try view.find(text: expectedUnit)
                        _ = try view.find(text: expectedTime)
                    }
                }
            }
        }
    }

    @Test func theReadingIsOneAccessibilityElementSayingThePressureAndTheTime() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let reading = PressureReading(
                    pressure: Measurement(value: 101.325, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_320),
                    source: .barometer
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let saved = SingleValueSubject<[PressureReading]>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { [PressureReading]() }.eraseToAnyUnitOfWork() }
                given(historyStore).append(.any).willProduce { readings in
                    DeferredTask { try saved.send(readings) }.eraseToAnyUnitOfWork()
                }
                Container.barometerService.register { barometerService }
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
                Container.migraineLogClock.register { MockWallClock() }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let expected = "Air pressure 29.92 inches of mercury, from your phone's barometer, updated 3:42\u{202F}PM"

                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let sut = HomeView()
                var actual: String?
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    let continuation = try await started.execute()
                    continuation.yield(reading)
                    _ = try await saved.execute()

                    try await sut.inspection.inspect { view in
                        actual = try view.find(viewWithAccessibilityIdentifier: "pressure").accessibilityLabel().string()
                    }
                }

                #expect(actual == expected)
            }
        }
    }

    @Test func eachReadingIsSavedToTheHistoryOnce() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let first = PressureReading(
                    pressure: Measurement(value: 101.325, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_320),
                    source: .barometer
                )
                let second = PressureReading(
                    pressure: Measurement(value: 100.9, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_620),
                    source: .barometer
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let firstSaved = SingleValueSubject<Void>()
                let secondSaved = SingleValueSubject<Void>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { [PressureReading]() }.eraseToAnyUnitOfWork() }
                given(historyStore)
                    .append(.value([first])).willProduce { _ in DeferredTask { try firstSaved.send() }.eraseToAnyUnitOfWork() }
                    .append(.value([second])).willProduce { _ in DeferredTask { try secondSaved.send() }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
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
                Container.migraineLogClock.register { MockWallClock() }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let expected = "29.80"

                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let sut = HomeView()
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    let continuation = try await started.execute()
                    continuation.yield(first)
                    try await firstSaved.execute()
                    continuation.yield(second)
                    try await secondSaved.execute()

                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: expected)
                    }
                }

                verify(historyStore)
                    .append(.value([first])).called(.once)
                    .append(.value([second])).called(.once)
                    .append(.any).called(2)
            }
        }
    }

    // The second reading comes 30 seconds into the first's minute, the third at the start of the
    // next. Readings are handled in the order they come, so once the third is saved the second has
    // been handled too.
    @Test func onlyTheFirstReadingOfEachMinuteIsSavedToTheHistory() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let first = PressureReading(
                    pressure: Measurement(value: 101.325, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_320),
                    source: .barometer
                )
                let second = PressureReading(
                    pressure: Measurement(value: 101.2, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_350),
                    source: .barometer
                )
                let third = PressureReading(
                    pressure: Measurement(value: 100.9, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_380),
                    source: .barometer
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let firstSaved = SingleValueSubject<Void>()
                let thirdSaved = SingleValueSubject<Void>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { [PressureReading]() }.eraseToAnyUnitOfWork() }
                given(historyStore)
                    .append(.value([first])).willProduce { _ in DeferredTask { try firstSaved.send() }.eraseToAnyUnitOfWork() }
                    .append(.value([second])).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                    .append(.value([third])).willProduce { _ in DeferredTask { try thirdSaved.send() }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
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
                Container.migraineLogClock.register { MockWallClock() }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewTests.\(UUID().uuidString)"))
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
                let sut = HomeView()

                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    let continuation = try await started.execute()
                    continuation.yield(first)
                    try await firstSaved.execute()
                    continuation.yield(second)
                    continuation.yield(third)
                    try await thirdSaved.execute()
                }

                verify(historyStore)
                    .append(.value([first])).called(.once)
                    .append(.value([second])).called(.never)
                    .append(.value([third])).called(.once)
                    .append(.any).called(2)
            }
        }
    }

    @Test func aFailedSaveLeavesTheReadingOnTheScreenAndTheNextReadingStillShows() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let first = PressureReading(
                    pressure: Measurement(value: 101.325, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_320),
                    source: .barometer
                )
                let second = PressureReading(
                    pressure: Measurement(value: 100.9, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_620),
                    source: .barometer
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let firstFailed = SingleValueSubject<Void>()
                let secondFailed = SingleValueSubject<Void>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { [PressureReading]() }.eraseToAnyUnitOfWork() }
                given(historyStore)
                    .append(.value([first])).willProduce { _ in
                        DeferredTask {
                            try? firstFailed.send()
                            throw PressureHistoryError.cannotSave
                        }.eraseToAnyUnitOfWork()
                    }
                    .append(.value([second])).willProduce { _ in
                        DeferredTask {
                            try? secondFailed.send()
                            throw PressureHistoryError.cannotSave
                        }.eraseToAnyUnitOfWork()
                    }
                Container.barometerService.register { barometerService }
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
                Container.migraineLogClock.register { MockWallClock() }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let expectedFirst = "29.92"
                let expectedSecond = "29.80"

                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let sut = HomeView()
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    let continuation = try await started.execute()
                    continuation.yield(first)
                    try await firstFailed.execute()
                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: expectedFirst)
                    }
                    continuation.yield(second)
                    try await secondFailed.execute()

                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: expectedSecond)
                    }
                }
            }
        }
    }

    @Test func aSlowSaveDoesNotHoldTheNextReadingBack() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let first = PressureReading(
                    pressure: Measurement(value: 101.325, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_320),
                    source: .barometer
                )
                let second = PressureReading(
                    pressure: Measurement(value: 100.9, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_620),
                    source: .barometer
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let firstSaving = SingleValueSubject<Void>()
                let releaseFirst = SingleValueSubject<Void>()
                let secondSaved = SingleValueSubject<Void>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { [PressureReading]() }.eraseToAnyUnitOfWork() }
                given(historyStore)
                    .append(.value([first])).willProduce { _ in
                        DeferredTask {
                            try? firstSaving.send()
                            try await releaseFirst.execute()
                        }.eraseToAnyUnitOfWork()
                    }
                    .append(.value([second])).willProduce { _ in DeferredTask { try secondSaved.send() }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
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
                Container.migraineLogClock.register { MockWallClock() }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let expected = "29.80"

                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let sut = HomeView()
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    let continuation = try await started.execute()
                    continuation.yield(first)
                    try await firstSaving.execute()
                    continuation.yield(second)
                    try await secondSaved.execute()

                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: expected)
                    }
                    try? releaseFirst.send()
                }
            }
        }
    }

    @Test func leavingTheScreenCancelsTheSaveStillRunning() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let reading = PressureReading(
                    pressure: Measurement(value: 101.325, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_320),
                    source: .barometer
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let saving = SingleValueSubject<Void>()
                let neverReleased = SingleValueSubject<Void>()
                let cancelled = SingleValueSubject<Void>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { [PressureReading]() }.eraseToAnyUnitOfWork() }
                given(historyStore).append(.any).willProduce { _ in
                    DeferredTask {
                        try? saving.send()
                        do {
                            try await neverReleased.execute()
                        } catch {
                            try? cancelled.send()
                            throw error
                        }
                    }.eraseToAnyUnitOfWork()
                }
                Container.barometerService.register { barometerService }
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
                Container.migraineLogClock.register { MockWallClock() }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewTests.\(UUID().uuidString)"))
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
                let sut = HomeView()
                try await ViewHosting.host(sut) {
                    let continuation = try await started.execute()
                    continuation.yield(reading)
                    try await saving.execute()
                }
                try await cancelled.execute()

                verify(historyStore).append(.any).called(.once)
            }
        }
    }

    @Test func onADeviceWithNoBarometerAndNoWeatherReadingTheScreenWaitsForTheWeatherAndSaysNothingOfABarometer() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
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
                // The history is read up to now when the barometer ends before its first reading.
                let wallClock = MockWallClock()
                given(wallClock).now.willReturn(Date(timeIntervalSince1970: 1_797_350_400))
                Container.migraineLogClock.register { wallClock }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let expectedTitle = "Waiting for the weather"
                let expectedDetail = "The pressure from the weather service shows here shortly."

                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let sut = HomeView()
                var actualWords: [String] = []
                try await ViewHosting.host(sut) {
                    let continuation = try await started.execute()
                    continuation.finish(throwing: .unavailable)
                    // The error reaches the screen a step after the readings end, so the test inspects until it shows.
                    let inspection = sut.inspection
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedTitle) }) != nil,
                        timeout: .seconds(5)
                    )

                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: expectedTitle)
                        _ = try view.find(text: expectedDetail)
                        _ = try view.find(viewWithAccessibilityIdentifier: "pressure")
                        actualWords = try view.findAll(ViewType.Text.self).map { try $0.string() }
                    }
                }

                let actualMentionsABarometer = actualWords.contains { $0.localizedCaseInsensitiveContains("barometer") }
                #expect(!actualMentionsABarometer)
                verify(historyStore).append(.any).called(.never)
            }
        }
    }

    @Test func theScreenOffersSettingsWhenMotionAccessIsOff() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let opened = SingleValueSubject<URL>()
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
                // The history is read up to now when the barometer ends before its first reading.
                let wallClock = MockWallClock()
                given(wallClock).now.willReturn(Date(timeIntervalSince1970: 1_797_350_400))
                Container.migraineLogClock.register { wallClock }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let expected = try #require(URL(string: UIApplication.openSettingsURLString))

                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let sut = HomeView()
                try await ViewHosting.host(
                    sut.environment(\.openURL, OpenURLAction { url in
                        try? opened.send(url)
                        return .handled
                    })
                ) {
                    let continuation = try await started.execute()
                    continuation.finish(throwing: .notAuthorized)
                    // The error reaches the screen a step after the readings end, so the test inspects until it shows.
                    let inspection = sut.inspection
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "Motion access is off") }) != nil,
                        timeout: .seconds(5)
                    )

                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: "Motion access is off")
                        try view.find(button: "Open Settings").tap()
                    }
                }
                let actual = try await opened.execute()

                #expect(actual == expected)
            }
        }
    }

    @Test func theSettingsButtonSaysWhatItIsFor() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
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
                // The history is read up to now when the barometer ends before its first reading.
                let wallClock = MockWallClock()
                given(wallClock).now.willReturn(Date(timeIntervalSince1970: 1_797_350_400))
                Container.migraineLogClock.register { wallClock }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let expected = "Open Settings to turn on Motion & Fitness"

                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let sut = HomeView()
                var actual: String?
                try await ViewHosting.host(sut) {
                    let continuation = try await started.execute()
                    continuation.finish(throwing: .notAuthorized)
                    // The error reaches the screen a step after the readings end, so the test inspects until it shows.
                    let inspection = sut.inspection
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "Motion access is off") }) != nil,
                        timeout: .seconds(5)
                    )

                    try await sut.inspection.inspect { view in
                        actual = try view.find(button: "Open Settings").accessibilityLabel().string()
                    }
                }

                #expect(actual == expected)
            }
        }
    }

    @Test func theLastReadingStaysWhenTheReadingsEndWithoutAnError() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let reading = PressureReading(
                    pressure: Measurement(value: 101.325, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_320),
                    source: .barometer
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let saved = SingleValueSubject<Void>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { [PressureReading]() }.eraseToAnyUnitOfWork() }
                given(historyStore).append(.any).willProduce { _ in DeferredTask { try saved.send() }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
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
                Container.migraineLogClock.register { MockWallClock() }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let expected = "29.92"

                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let sut = HomeView()
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    let continuation = try await started.execute()
                    continuation.yield(reading)
                    try await saved.execute()
                    continuation.finish()

                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: expected)
                    }
                }
            }
        }
    }

    @Test func aReadingSavedOnceThePersonHasAllowedTheLocationCarriesIt() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let reading = PressureReading(
                    pressure: Measurement(value: 101.325, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_320),
                    source: .barometer
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let saved = SingleValueSubject<[PressureReading]>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { [PressureReading]() }.eraseToAnyUnitOfWork() }
                given(historyStore).append(.any).willProduce { readings in
                    DeferredTask { try saved.send(readings) }.eraseToAnyUnitOfWork()
                }
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask { LocationService::Coordinate(latitude: 51.51, longitude: -0.13) }.eraseToAnyUnitOfWork()
                }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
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
                Container.migraineLogClock.register { MockWallClock() }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let expected = [
                    PressureReading(
                        pressure: Measurement(value: 101.325, unit: .kilopascals),
                        timestamp: Date(timeIntervalSince1970: 1_797_349_320),
                        source: .barometer,
                        location: BarometerService::Coordinate(latitude: 51.51, longitude: -0.13)
                    )
                ]

                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let sut = HomeView()
                var actual: [PressureReading]?
                try await ViewHosting.host(sut) {
                    let continuation = try await started.execute()
                    continuation.yield(reading)
                    actual = try await saved.execute()
                }

                #expect(actual == expected)
            }
        }
    }

    @Test(arguments: [LocationError.notAuthorized, .unavailable])
    func aReadingSavedWithoutALocationIsKeptWithNone(error: LocationError) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let reading = PressureReading(
                    pressure: Measurement(value: 101.325, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_320),
                    source: .barometer
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let saved = SingleValueSubject<[PressureReading]>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { [PressureReading]() }.eraseToAnyUnitOfWork() }
                given(historyStore).append(.any).willProduce { readings in
                    DeferredTask { try saved.send(readings) }.eraseToAnyUnitOfWork()
                }
                // notAuthorized is a person who refused, or was never asked; unavailable, a device
                // that couldn't tell where it is.
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask<LocationService::Coordinate> { throw error }.eraseToAnyUnitOfWork()
                }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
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
                Container.migraineLogClock.register { MockWallClock() }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let expected = [reading]

                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let sut = HomeView()
                var actual: [PressureReading]?
                try await ViewHosting.host(sut) {
                    let continuation = try await started.execute()
                    continuation.yield(reading)
                    actual = try await saved.execute()
                }

                #expect(actual == expected)
                #expect(actual?.first?.location == nil)
            }
        }
    }

    @Test func theReadingShowsBeforeItsLocationArrives() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let reading = PressureReading(
                    pressure: Measurement(value: 101.325, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_320),
                    source: .barometer
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let locating = SingleValueSubject<Void>()
                let releaseLocation = SingleValueSubject<Void>()
                let saved = SingleValueSubject<[PressureReading]>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { [PressureReading]() }.eraseToAnyUnitOfWork() }
                given(historyStore).append(.any).willProduce { readings in
                    DeferredTask { try saved.send(readings) }.eraseToAnyUnitOfWork()
                }
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask {
                        try? locating.send()
                        try await releaseLocation.execute()
                        return LocationService::Coordinate(latitude: 40.71, longitude: -74.01)
                    }.eraseToAnyUnitOfWork()
                }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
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
                Container.migraineLogClock.register { MockWallClock() }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let expectedPressure = "29.92"
                let expectedLocation = BarometerService::Coordinate(latitude: 40.71, longitude: -74.01)

                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let sut = HomeView()
                var actual: [PressureReading]?
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    let continuation = try await started.execute()
                    continuation.yield(reading)
                    try await locating.execute()
                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: expectedPressure)
                    }
                    verify(historyStore).append(.any).called(.never)
                    try releaseLocation.send()
                    actual = try await saved.execute()
                }

                #expect(actual?.first?.location == expectedLocation)
            }
        }
    }

    // The real preference, over a defaults suite of the test's own, unique to the run since defaults
    // are shared between processes, and removed when the test ends, so what the screen shows comes
    // from the preference's own default.
    @Test func aPersonWhoHasNotPickedAUnitSeesInchesOfMercury() async throws {
        let suiteName = "HomeViewTests.notPicked.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        try await withMainSerialExecutor {
            try await withTestContainer {
                let reading = PressureReading(
                    pressure: Measurement(value: 101.325, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_320),
                    source: .barometer
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let saved = SingleValueSubject<Void>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { [PressureReading]() }.eraseToAnyUnitOfWork() }
                given(historyStore).append(.any).willProduce { _ in DeferredTask { try saved.send() }.eraseToAnyUnitOfWork() }
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
                }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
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
                Container.migraineLogClock.register { MockWallClock() }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let homeDefaults = try #require(UserDefaults(suiteName: "HomeViewTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { homeDefaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                Container.pressureUnitDefaults.register { defaults }
                Container.pressureUnitPreference.useProduction()
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let expectedPressure = "29.92"
                let expectedUnit = "inHg"

                let sut = HomeView()
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    let continuation = try await started.execute()
                    continuation.yield(reading)
                    try await saved.execute()

                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: expectedPressure)
                        _ = try view.find(text: expectedUnit)
                    }
                }
            }
        }
    }

    @Test func aPersonWhoPickedHectopascalsSeesWholeHectopascals() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let reading = PressureReading(
                    pressure: Measurement(value: 101.325, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_320),
                    source: .barometer
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let saved = SingleValueSubject<Void>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { [PressureReading]() }.eraseToAnyUnitOfWork() }
                given(historyStore).append(.any).willProduce { _ in DeferredTask { try saved.send() }.eraseToAnyUnitOfWork() }
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
                }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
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
                Container.migraineLogClock.register { MockWallClock() }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let expectedPressure = "1013"
                let expectedUnit = "hPa"
                let expectedLabel = "Air pressure 1013 hectopascals, from your phone's barometer, updated 3:42\u{202F}PM"

                let sut = HomeView()
                var actualLabel: String?
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    let continuation = try await started.execute()
                    continuation.yield(reading)
                    try await saved.execute()

                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: expectedPressure)
                        _ = try view.find(text: expectedUnit)
                        actualLabel = try view.find(viewWithAccessibilityIdentifier: "pressure").accessibilityLabel().string()
                    }
                }

                #expect(actualLabel == expectedLabel)
                verify(unitPreference).setUnit(.any).called(.never)
            }
        }
    }

    // The real preference over a defaults suite of the test's own. The screen is hosted in a view
    // that takes it away and puts the same value back, as the tab bar does when the person goes to
    // Settings and back, and the pick changes while it is away. Back on screen, its state starts
    // from the unit read when it was made, so only reading the preference again as it appears shows
    // the new one. Each time it shows, the mocked barometer hands the test a fresh continuation.
    @Test func theScreenShowsTheUnitPickedWhileItWasAwayWhenItShowsAgain() async throws {
        final class Presence: ObservableObject {
            @Published var isShown = true
        }
        struct Host: View {
            let screen: HomeView
            @ObservedObject var presence: Presence
            let onDisappear: () -> Void

            var body: some View {
                if presence.isShown {
                    screen.onDisappear(perform: onDisappear)
                }
            }
        }
        let suiteName = "HomeViewTests.pickedWhileAway.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        try await withMainSerialExecutor {
            try await withTestContainer {
                let reading = PressureReading(
                    pressure: Measurement(value: 101.325, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_320),
                    source: .barometer
                )
                let (starts, start) = AsyncStream.makeStream(of: PressureReadings.Continuation.self)
                let (saves, save) = AsyncStream.makeStream(of: Void.self)
                let (disappearances, disappeared) = AsyncStream.makeStream(of: Void.self)
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { start.yield($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { [PressureReading]() }.eraseToAnyUnitOfWork() }
                given(historyStore).append(.any).willProduce { _ in
                    DeferredTask { save.yield() }.eraseToAnyUnitOfWork()
                }
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
                }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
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
                Container.migraineLogClock.register { MockWallClock() }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let homeDefaults = try #require(UserDefaults(suiteName: "HomeViewTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { homeDefaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                Container.pressureUnitDefaults.register { defaults }
                Container.pressureUnitPreference.useProduction()
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let presence = Presence()
                var before: Bool?
                var after: Bool?

                let sut = HomeView()
                let host = Host(screen: sut, presence: presence) { disappeared.yield() }
                try await ViewHosting.host(host.environment(\.locale, Locale(identifier: "en_US"))) {
                    var startsIterator = starts.makeAsyncIterator()
                    var savesIterator = saves.makeAsyncIterator()
                    var disappearancesIterator = disappearances.makeAsyncIterator()
                    try #require(await startsIterator.next()).yield(reading)
                    try #require(await savesIterator.next())
                    try await sut.inspection.inspect { view in
                        before = (try? view.find(text: "29.92")) != nil
                    }
                    presence.isShown = false
                    try #require(await disappearancesIterator.next())
                    Container.pressureUnitPreference().setUnit(.hectopascals)
                    presence.isShown = true
                    try #require(await startsIterator.next()).yield(reading)
                    try #require(await savesIterator.next())

                    try await sut.inspection.inspect { view in
                        after = (try? view.find(text: "1013")) != nil
                    }
                }

                #expect(before == true)
                #expect(after == true)
            }
        }
    }
}
