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
import Synchronization
import Testing
import ViewInspector
import WeatherHistory
@testable import HomeFeature
@testable import PressureUnits

// The offer to start a new history over an earlier one this iPhone can't open (MT-36). The barometer's
// sequence sends its continuation through `started`, and the test yields one reading, which makes the
// screen read the history; a history that throws missingDataKey or wrongDataKey, or a save to the log
// that fails, starts the check: both stores are asked, then key sharing runs a pass, then they are
// asked again. The stores and key sharing are mocks the test steers. What follows a store's answer is
// written on the main actor's one serial executor, so the test inspects until it shows
// (`wait(until:timeout:)`, which fails after five seconds rather than spinning until the suite's time
// limit). See HomeViewTests.swift for withMainSerialExecutor.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HomeViewStartOverTests {
    @Test(arguments: [KeySharingOutcome.localOnly, .awaitingKey, .shared], [PressureHistoryError.missingDataKey, .wrongDataKey])
    func aHistoryUnderAMissingKeyIsOfferedANewStartOnceKeySharingEndsWithoutTheKey(
        outcome: KeySharingOutcome,
        failure: PressureHistoryError
    ) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let reading = PressureReading(
                    pressure: Measurement(value: 101.325, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_320),
                    source: .barometer
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore)
                    .readings(in: .any).willProduce { _ in DeferredTask<[PressureReading]> { throw failure }.eraseToAnyUnitOfWork() }
                    .append(.any).willProduce { _ in DeferredTask { throw failure }.eraseToAnyUnitOfWork() }
                    .holdsRecordsUnderMissingKeys().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
                    .holdsRecordsUnderMissingKeys().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .removeRecordsUnderMissingKeys().willProduce { DeferredTask {}.eraseToAnyUnitOfWork() }
                let keySharing = MockDataKeySharing()
                given(keySharing).run().willProduce { DeferredTask { outcome }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
                }
                Container.locationService.register { locationService }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.register { migraineLog }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_320))
                Container.migraineLogClock.register { clock }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewStartOverTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { keySharing }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let expectedTitle = "Your earlier history can't be opened on this iPhone"
                let expectedDetails = [
                    "This iPhone no longer has the key to your pressure readings and pain log.",
                    "New readings and pain you log can't be saved until you start a new history.",
                    "Your earlier history will be removed from this iPhone and can't be brought back here."
                ]
                var actualHint: String?

                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    let continuation = try await started.execute()
                    continuation.yield(reading)
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Start a new history") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: expectedTitle)
                        for detail in expectedDetails {
                            _ = try view.find(text: detail)
                        }
                        actualHint = try view.find(button: "Start a new history").accessibilityHint().string()
                    }
                }

                #expect(actualHint == "Asks before anything is removed.")
                verify(keySharing).run().called(.once)
                // Nothing is removed until the person asks.
                verify(historyStore).removeRecordsUnderMissingKeys().called(.never)
                verify(migraineLog).removeRecordsUnderMissingKeys().called(.never)
            }
        }
    }

    @Test func whileKeySharingsPassMayStillBringTheKeyTheScreenOffersNothing() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let reading = PressureReading(
                    pressure: Measurement(value: 101.325, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_320),
                    source: .barometer
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore)
                    .readings(in: .any).willProduce { _ in
                        DeferredTask<[PressureReading]> { throw PressureHistoryError.missingDataKey }.eraseToAnyUnitOfWork()
                    }
                    .append(.any).willProduce { _ in DeferredTask { throw PressureHistoryError.missingDataKey }.eraseToAnyUnitOfWork() }
                    .holdsRecordsUnderMissingKeys().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                    .removeRecordsUnderMissingKeys().willProduce { DeferredTask {}.eraseToAnyUnitOfWork() }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
                    .holdsRecordsUnderMissingKeys().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .removeRecordsUnderMissingKeys().willProduce { DeferredTask {}.eraseToAnyUnitOfWork() }
                // The pass runs until the test lets it end.
                let passStarted = SingleValueSubject<Void>()
                let passEnds = SingleValueSubject<Void>()
                let keySharing = MockDataKeySharing()
                given(keySharing).run().willProduce {
                    DeferredTask {
                        try? passStarted.send()
                        try await passEnds.execute()
                        return KeySharingOutcome.awaitingKey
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
                Container.migraineLogStore.register { migraineLog }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_320))
                Container.migraineLogClock.register { clock }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewStartOverTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { keySharing }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                var actualWhileRunning: Bool?
                let expectedReading = "29.92"

                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    let continuation = try await started.execute()
                    continuation.yield(reading)
                    try await passStarted.execute()
                    try await sut.inspection.inspect { view in
                        actualWhileRunning = (try? view.find(button: "Start a new history")) != nil
                        _ = try view.find(text: expectedReading)
                    }

                    try passEnds.send()
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Start a new history") }) != nil,
                        timeout: .seconds(5)
                    )
                }

                #expect(actualWhileRunning == false)
            }
        }
    }

    @Test(arguments: [KeySharingError.networkFailure, .timedOut, .notAuthenticated, .failure])
    func aPassThatFailsSaysNothingOfTheKeySoNothingIsOffered(failure: KeySharingError) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let reading = PressureReading(
                    pressure: Measurement(value: 101.325, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_320),
                    source: .barometer
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore)
                    .readings(in: .any).willProduce { _ in
                        DeferredTask<[PressureReading]> { throw PressureHistoryError.missingDataKey }.eraseToAnyUnitOfWork()
                    }
                    .append(.any).willProduce { _ in DeferredTask { throw PressureHistoryError.missingDataKey }.eraseToAnyUnitOfWork() }
                    .holdsRecordsUnderMissingKeys().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                    .removeRecordsUnderMissingKeys().willProduce { DeferredTask {}.eraseToAnyUnitOfWork() }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
                    .holdsRecordsUnderMissingKeys().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .removeRecordsUnderMissingKeys().willProduce { DeferredTask {}.eraseToAnyUnitOfWork() }
                let passFailed = SingleValueSubject<Void>()
                let keySharing = MockDataKeySharing()
                given(keySharing).run().willProduce {
                    DeferredTask<KeySharingOutcome> {
                        try? passFailed.send()
                        throw failure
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
                Container.migraineLogStore.register { migraineLog }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_320))
                Container.migraineLogClock.register { clock }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewStartOverTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { keySharing }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                var actual: Bool?

                let sut = HomeView()
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    let continuation = try await started.execute()
                    continuation.yield(reading)
                    try await passFailed.execute()
                    try await sut.inspection.inspect { view in
                        actual = (try? view.find(text: "Your earlier history can't be opened on this iPhone")) != nil
                    }
                }

                #expect(actual == false)
                // Asked once before the pass, and not again after it failed.
                verify(historyStore).holdsRecordsUnderMissingKeys().called(.once)
                verify(historyStore).removeRecordsUnderMissingKeys().called(.never)
            }
        }
    }

    @Test func aPassThatBringsTheMissingKeyOffersNothing() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let reading = PressureReading(
                    pressure: Measurement(value: 101.325, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_320),
                    source: .barometer
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let askedAgain = SingleValueSubject<Void>()
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore)
                    .readings(in: .any).willProduce { _ in
                        DeferredTask<[PressureReading]> { throw PressureHistoryError.missingDataKey }.eraseToAnyUnitOfWork()
                    }
                    .append(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
                    .holdsRecordsUnderMissingKeys().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                    .holdsRecordsUnderMissingKeys().willProduce {
                        DeferredTask {
                            try? askedAgain.send()
                            return false
                        }.eraseToAnyUnitOfWork()
                    }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
                    .holdsRecordsUnderMissingKeys().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .removeRecordsUnderMissingKeys().willProduce { DeferredTask {}.eraseToAnyUnitOfWork() }
                let keySharing = MockDataKeySharing()
                given(keySharing).run().willProduce { DeferredTask { KeySharingOutcome.shared }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
                }
                Container.locationService.register { locationService }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.register { migraineLog }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_320))
                Container.migraineLogClock.register { clock }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewStartOverTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { keySharing }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                var actual: Bool?

                let sut = HomeView()
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    let continuation = try await started.execute()
                    continuation.yield(reading)
                    try await askedAgain.execute()
                    try await sut.inspection.inspect { view in
                        actual = (try? view.find(text: "Your earlier history can't be opened on this iPhone")) != nil
                    }
                }

                #expect(actual == false)
                verify(keySharing).run().called(.once)
            }
        }
    }

    @Test func aHistoryThatFailsForAnotherReasonRunsNoPassAndOffersNothing() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let reading = PressureReading(
                    pressure: Measurement(value: 101.325, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_320),
                    source: .barometer
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let read = SingleValueSubject<Void>()
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore)
                    .readings(in: .any).willProduce { _ in
                        DeferredTask<[PressureReading]> {
                            try? read.send()
                            throw PressureHistoryError.cannotFetch
                        }.eraseToAnyUnitOfWork()
                    }
                    .append(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
                    .holdsRecordsUnderMissingKeys().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .removeRecordsUnderMissingKeys().willProduce { DeferredTask {}.eraseToAnyUnitOfWork() }
                let keySharing = MockDataKeySharing()
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
                }
                Container.locationService.register { locationService }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.register { migraineLog }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_320))
                Container.migraineLogClock.register { clock }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewStartOverTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { keySharing }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                var actual: Bool?

                let sut = HomeView()
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    let continuation = try await started.execute()
                    continuation.yield(reading)
                    try await read.execute()
                    try await sut.inspection.inspect { view in
                        actual = (try? view.find(text: "Your earlier history can't be opened on this iPhone")) != nil
                    }
                }

                #expect(actual == false)
                verify(historyStore).holdsRecordsUnderMissingKeys().called(.never)
                verify(keySharing).run().called(.never)
            }
        }
    }

    @Test(arguments: [MigraineLogError.missingDataKey, .wrongDataKey])
    func aLogSaveThatFailsForAMissingKeyIsOfferedANewStart(failure: MigraineLogError) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore)
                    .holdsRecordsUnderMissingKeys().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask<[MigraineEntry]> { throw failure }.eraseToAnyUnitOfWork() }
                    .append(.any).willProduce { _ in DeferredTask { throw failure }.eraseToAnyUnitOfWork() }
                    .holdsRecordsUnderMissingKeys().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                let keySharing = MockDataKeySharing()
                given(keySharing).run().willProduce { DeferredTask { KeySharingOutcome.awaitingKey }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
                }
                Container.locationService.register { locationService }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.register { migraineLog }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_320))
                Container.migraineLogClock.register { clock }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewStartOverTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { keySharing }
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
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    _ = try await started.execute()
                    try await sut.inspection.inspect { view in
                        try view.find(button: "I have a migraine").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Start a new history") }) != nil,
                        timeout: .seconds(5)
                    )
                }

                verify(keySharing).run().called(.once)
                verify(migraineLog).removeRecordsUnderMissingKeys().called(.never)
            }
        }
    }

    // The log fails for a missing key, but neither it nor the history holds a record under one: the
    // hunches, sealed under the same key, are what can't be opened, so the new start is offered.
    @Test func hunchesUnderAMissingKeyAreOfferedANewStart() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore)
                    .holdsRecordsUnderMissingKeys().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in
                        DeferredTask<[MigraineEntry]> { throw MigraineLogError.missingDataKey }.eraseToAnyUnitOfWork()
                    }
                    .append(.any).willProduce { _ in DeferredTask { throw MigraineLogError.missingDataKey }.eraseToAnyUnitOfWork() }
                    .holdsRecordsUnderMissingKeys().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                let hunchStore = MockHunchStore()
                given(hunchStore)
                    .holdsRecordsUnderMissingKeys().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                let keySharing = MockDataKeySharing()
                given(keySharing).run().willProduce { DeferredTask { KeySharingOutcome.awaitingKey }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
                }
                Container.locationService.register { locationService }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.register { migraineLog }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_320))
                Container.migraineLogClock.register { clock }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewStartOverTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { keySharing }
                Container.hunchStore.register { hunchStore }
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()

                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    _ = try await started.execute()
                    try await sut.inspection.inspect { view in
                        try view.find(button: "I have a migraine").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Start a new history") }) != nil,
                        timeout: .seconds(5)
                    )
                }

                verify(keySharing).run().called(.once)
                verify(hunchStore).holdsRecordsUnderMissingKeys().called(2)
                verify(hunchStore).removeRecordsUnderMissingKeys().called(.never)
            }
        }
    }

    @Test func startingANewHistoryAsksFirstAndNotNowRemovesNothing() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let reading = PressureReading(
                    pressure: Measurement(value: 101.325, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_320),
                    source: .barometer
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore)
                    .readings(in: .any).willProduce { _ in
                        DeferredTask<[PressureReading]> { throw PressureHistoryError.missingDataKey }.eraseToAnyUnitOfWork()
                    }
                    .append(.any).willProduce { _ in DeferredTask { throw PressureHistoryError.missingDataKey }.eraseToAnyUnitOfWork() }
                    .holdsRecordsUnderMissingKeys().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                    .removeRecordsUnderMissingKeys().willProduce { DeferredTask {}.eraseToAnyUnitOfWork() }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
                    .holdsRecordsUnderMissingKeys().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .removeRecordsUnderMissingKeys().willProduce { DeferredTask {}.eraseToAnyUnitOfWork() }
                let keySharing = MockDataKeySharing()
                given(keySharing).run().willProduce { DeferredTask { KeySharingOutcome.localOnly }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
                }
                Container.locationService.register { locationService }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.register { migraineLog }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_320))
                Container.migraineLogClock.register { clock }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewStartOverTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { keySharing }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let expectedQuestion = "Start a new history?"
                let expectedDetails = [
                    "Your earlier readings and pain log will be removed from this iPhone. You can't undo this.",
                    "Nothing changes on your other devices."
                ]
                var actualOfferWhileAsking: Bool?

                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    let continuation = try await started.execute()
                    continuation.yield(reading)
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Start a new history") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Start a new history").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedQuestion) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        for detail in expectedDetails {
                            _ = try view.find(text: detail)
                        }
                        _ = try view.find(button: "Start over")
                        actualOfferWhileAsking = (try? view.find(button: "Start a new history")) != nil
                        try view.find(button: "Not now").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Start a new history") }) != nil,
                        timeout: .seconds(5)
                    )
                }

                #expect(actualOfferWhileAsking == false)
                verify(historyStore).removeRecordsUnderMissingKeys().called(.never)
                verify(migraineLog).removeRecordsUnderMissingKeys().called(.never)
            }
        }
    }

    @Test func startingOverRemovesTheHistorysThenTheLogsThenTheHunchesRecordsAndSaysANewHistoryStarted() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let reading = PressureReading(
                    pressure: Measurement(value: 101.325, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_320),
                    source: .barometer
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let removals = Mutex<[String]>([])
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore)
                    .readings(in: .any).willProduce { _ in
                        DeferredTask<[PressureReading]> { throw PressureHistoryError.missingDataKey }.eraseToAnyUnitOfWork()
                    }
                    .append(.any).willProduce { _ in DeferredTask { throw PressureHistoryError.missingDataKey }.eraseToAnyUnitOfWork() }
                    .holdsRecordsUnderMissingKeys().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                    .removeRecordsUnderMissingKeys().willProduce {
                        DeferredTask { removals.withLock { $0.append("history") } }.eraseToAnyUnitOfWork()
                    }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
                    .holdsRecordsUnderMissingKeys().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .removeRecordsUnderMissingKeys().willProduce { DeferredTask { removals.withLock { $0.append("log") } }.eraseToAnyUnitOfWork() }
                let hunchStore = MockHunchStore()
                given(hunchStore)
                    .holdsRecordsUnderMissingKeys().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .removeRecordsUnderMissingKeys().willProduce {
                        DeferredTask { removals.withLock { $0.append("hunches") } }.eraseToAnyUnitOfWork()
                    }
                let keySharing = MockDataKeySharing()
                given(keySharing).run().willProduce { DeferredTask { KeySharingOutcome.localOnly }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
                }
                Container.locationService.register { locationService }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.register { migraineLog }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_320))
                Container.migraineLogClock.register { clock }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewStartOverTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { keySharing }
                Container.hunchStore.register { hunchStore }
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let expectedTitle = "A new history has started"
                let expectedDetail = "New readings and the pain you log are saved from now on."
                let expectedRemovals = ["history", "log", "hunches"]

                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    let continuation = try await started.execute()
                    continuation.yield(reading)
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Start a new history") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Start a new history").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Start over") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Start over").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedTitle) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: expectedDetail)
                    }
                }

                let actualRemovals = removals.withLock { $0 }
                #expect(actualRemovals == expectedRemovals)
                verify(historyStore).removeRecordsUnderMissingKeys().called(.once)
                verify(migraineLog).removeRecordsUnderMissingKeys().called(.once)
                verify(hunchStore).removeRecordsUnderMissingKeys().called(.once)
            }
        }
    }

    @Test func leavingTheScreenWhileKeySharingsPassRunsRemovesNothing() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let reading = PressureReading(
                    pressure: Measurement(value: 101.325, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_320),
                    source: .barometer
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore)
                    .readings(in: .any).willProduce { _ in
                        DeferredTask<[PressureReading]> { throw PressureHistoryError.missingDataKey }.eraseToAnyUnitOfWork()
                    }
                    .append(.any).willProduce { _ in DeferredTask { throw PressureHistoryError.missingDataKey }.eraseToAnyUnitOfWork() }
                    .holdsRecordsUnderMissingKeys().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                    .removeRecordsUnderMissingKeys().willProduce { DeferredTask {}.eraseToAnyUnitOfWork() }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
                    .holdsRecordsUnderMissingKeys().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .removeRecordsUnderMissingKeys().willProduce { DeferredTask {}.eraseToAnyUnitOfWork() }
                // The pass runs until the test lets it end, and says when it has, however it ends.
                let passStarted = SingleValueSubject<Void>()
                let passEnds = SingleValueSubject<Void>()
                let passEnded = SingleValueSubject<Void>()
                let keySharing = MockDataKeySharing()
                given(keySharing).run().willProduce {
                    DeferredTask {
                        defer { try? passEnded.send() }
                        try? passStarted.send()
                        try await passEnds.execute()
                        return KeySharingOutcome.localOnly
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
                Container.migraineLogStore.register { migraineLog }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_320))
                Container.migraineLogClock.register { clock }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewStartOverTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { keySharing }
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
                    continuation.yield(reading)
                    try await passStarted.execute()
                }
                // The screen is gone; the pass ends after it, or was cancelled with it.
                try? passEnds.send()
                try await passEnded.execute()

                verify(historyStore).removeRecordsUnderMissingKeys().called(.never)
                verify(migraineLog).removeRecordsUnderMissingKeys().called(.never)
            }
        }
    }

    @Test func leavingTheScreenWhileTheHistoryIsClearedStillClearsTheLog() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let reading = PressureReading(
                    pressure: Measurement(value: 101.325, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_320),
                    source: .barometer
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let logRemovals = Mutex(0)
                // The history's removal runs until the test lets it end.
                let historyRemovalStarted = SingleValueSubject<Void>()
                let historyRemovalEnds = SingleValueSubject<Void>()
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore)
                    .readings(in: .any).willProduce { _ in
                        DeferredTask<[PressureReading]> { throw PressureHistoryError.missingDataKey }.eraseToAnyUnitOfWork()
                    }
                    .append(.any).willProduce { _ in DeferredTask { throw PressureHistoryError.missingDataKey }.eraseToAnyUnitOfWork() }
                    .holdsRecordsUnderMissingKeys().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                    .removeRecordsUnderMissingKeys().willProduce {
                        DeferredTask {
                            try? historyRemovalStarted.send()
                            try await historyRemovalEnds.execute()
                        }.eraseToAnyUnitOfWork()
                    }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
                    .holdsRecordsUnderMissingKeys().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .removeRecordsUnderMissingKeys().willProduce { DeferredTask { logRemovals.withLock { $0 += 1 } }.eraseToAnyUnitOfWork() }
                let keySharing = MockDataKeySharing()
                given(keySharing).run().willProduce { DeferredTask { KeySharingOutcome.localOnly }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
                }
                Container.locationService.register { locationService }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.register { migraineLog }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_320))
                Container.migraineLogClock.register { clock }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewStartOverTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { keySharing }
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
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    let continuation = try await started.execute()
                    continuation.yield(reading)
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Start a new history") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Start a new history").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Start over") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Start over").tap()
                    }
                    try await historyRemovalStarted.execute()
                }
                // The screen is gone before the history's removal ends.
                try historyRemovalEnds.send()
                try await wait(until: logRemovals.withLock { $0 } == 1, timeout: .seconds(5))

                verify(historyStore).removeRecordsUnderMissingKeys().called(.once)
                verify(migraineLog).removeRecordsUnderMissingKeys().called(.once)
            }
        }
    }

    @Test(arguments: [PressureHistoryError.cannotOpenStore, .cannotSave, .cannotFetch, .dataKeyUnavailable, .cannotUnwrapDataKey])
    func aHistoryThatCannotBeClearedSaysTheNewHistoryDidNotStartAndTryAgainStartsOver(failure: PressureHistoryError) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let reading = PressureReading(
                    pressure: Measurement(value: 101.325, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_320),
                    source: .barometer
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore)
                    .readings(in: .any).willProduce { _ in
                        DeferredTask<[PressureReading]> { throw PressureHistoryError.missingDataKey }.eraseToAnyUnitOfWork()
                    }
                    .append(.any).willProduce { _ in DeferredTask { throw PressureHistoryError.missingDataKey }.eraseToAnyUnitOfWork() }
                    .holdsRecordsUnderMissingKeys().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                    .removeRecordsUnderMissingKeys().willProduce { DeferredTask { throw failure }.eraseToAnyUnitOfWork() }
                    .removeRecordsUnderMissingKeys().willProduce { DeferredTask {}.eraseToAnyUnitOfWork() }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
                    .holdsRecordsUnderMissingKeys().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .removeRecordsUnderMissingKeys().willProduce { DeferredTask {}.eraseToAnyUnitOfWork() }
                let keySharing = MockDataKeySharing()
                given(keySharing).run().willProduce { DeferredTask { KeySharingOutcome.localOnly }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
                }
                Container.locationService.register { locationService }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.register { migraineLog }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_320))
                Container.migraineLogClock.register { clock }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewStartOverTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { keySharing }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let expectedTitle = "The new history didn't start"
                let expectedDetail = "Unlock your iPhone and try again."

                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    let continuation = try await started.execute()
                    continuation.yield(reading)
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Start a new history") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Start a new history").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Start over") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Start over").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedTitle) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: expectedDetail)
                        try view.find(button: "Try again").tap()
                    }
                    // The log isn't reached once the history fails.
                    verify(migraineLog).removeRecordsUnderMissingKeys().called(.never)
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "A new history has started") }) != nil,
                        timeout: .seconds(5)
                    )
                }

                verify(historyStore).removeRecordsUnderMissingKeys().called(2)
                verify(migraineLog).removeRecordsUnderMissingKeys().called(.once)
            }
        }
    }

    @Test(arguments: [MigraineLogError.cannotOpenStore, .cannotSave, .cannotFetch, .dataKeyUnavailable, .cannotUnwrapDataKey])
    func aLogThatCannotBeClearedSaysTheNewHistoryDidNotStart(failure: MigraineLogError) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let reading = PressureReading(
                    pressure: Measurement(value: 101.325, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_320),
                    source: .barometer
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore)
                    .readings(in: .any).willProduce { _ in
                        DeferredTask<[PressureReading]> { throw PressureHistoryError.missingDataKey }.eraseToAnyUnitOfWork()
                    }
                    .append(.any).willProduce { _ in DeferredTask { throw PressureHistoryError.missingDataKey }.eraseToAnyUnitOfWork() }
                    .holdsRecordsUnderMissingKeys().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                    .removeRecordsUnderMissingKeys().willProduce { DeferredTask {}.eraseToAnyUnitOfWork() }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
                    .holdsRecordsUnderMissingKeys().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .removeRecordsUnderMissingKeys().willProduce { DeferredTask { throw failure }.eraseToAnyUnitOfWork() }
                let keySharing = MockDataKeySharing()
                given(keySharing).run().willProduce { DeferredTask { KeySharingOutcome.localOnly }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
                }
                Container.locationService.register { locationService }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.register { migraineLog }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_320))
                Container.migraineLogClock.register { clock }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewStartOverTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { keySharing }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let expectedTitle = "The new history didn't start"
                var actualStarted: Bool?

                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    let continuation = try await started.execute()
                    continuation.yield(reading)
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Start a new history") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Start a new history").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Start over") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Start over").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedTitle) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        _ = try view.find(button: "Try again")
                        actualStarted = (try? view.find(text: "A new history has started")) != nil
                    }
                }

                #expect(actualStarted == false)
                verify(historyStore).removeRecordsUnderMissingKeys().called(.once)
                verify(migraineLog).removeRecordsUnderMissingKeys().called(.once)
            }
        }
    }
}
