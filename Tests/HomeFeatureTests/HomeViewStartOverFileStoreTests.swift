import Afluent
import AfluentTesting
import Announcements
import BarometerService
import Clocks
import ConcurrencyExtras
import DependencyInjection
import EnvelopeEncryption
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

// Starting over from the home screen against the real stores, on files in a directory of the test's
// own, removed in a `defer` however the test ends: the history and the log were sealed under a key
// this iPhone no longer holds. The crypto is real; the data key store, which reaches the Keychain, and
// key sharing, which reaches iCloud, are mocks. A store that still held a record under the old key
// would throw wrongDataKey from a read over it, so a read that answers shows none is left. See
// HomeViewStartOverTests.swift for how the screen is driven.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HomeViewStartOverFileStoreTests {
    @Test func startingOverLeavesNoRecordUnderTheOldKeyAndWhatIsKeptAfterReadsBackUnderTheNewOne() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "HomeFeatureTests-\(UUID().uuidString)")
        let historyURL = directory.appending(path: "PressureHistory.store")
        let logURL = directory.appending(path: "MigraineLog.store")
        let everything = DateInterval(start: .distantPast, end: .distantFuture)
        let oldReading = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_300_000),
            source: .weather
        )
        let oldEntry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_300_000))
        let firstReading = PressureReading(
            pressure: Measurement(value: 101.325, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_349_320),
            source: .barometer
        )
        // A minute later, so the screen keeps it.
        let laterReading = PressureReading(
            pressure: Measurement(value: 101.4, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_349_400),
            source: .barometer
        )
        let newKey = DataKey()
        let writer = MockDataKeyStore()
        given(writer).dataKey().willReturn(DataKey())
        // The Keychain lost the key: none held, and the new one made when the person starts over.
        let reader = MockDataKeyStore()
        given(reader)
            .dataKey().willThrow(DataKeyError.missing)
            .dataKey(identifiedBy: .any).willThrow(DataKeyError.missing)
            .makeDataKey(for: .value(.personLogged)).willReturn(newKey)
        let relaunched = MockDataKeyStore()
        given(relaunched)
            .dataKey().willReturn(newKey)
            .dataKey(identifiedBy: .value(newKey.identifier)).willReturn(newKey)
        let expectedReadings = [laterReading]
        let expectedEntryCount = 1
        var actualReadings: [PressureReading] = []
        var actualEntryCount: Int?
        var actualReadingsAfterRelaunch: [PressureReading] = []
        var actualEntryCountAfterRelaunch: Int?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { writer }
                try await Container.pressureHistoryFileStore(historyURL).append([oldReading]).execute()
                try await Container.migraineLogFileStore(logURL).append(oldEntry).execute()
            }

            try await withMainSerialExecutor {
                try await withTestContainer {
                    Container.pressureHistoryFileStore.useProduction()
                    Container.migraineLogFileStore.useProduction()
                    Container.dataKeyStore.register { reader }
                    let historyStore = Container.pressureHistoryFileStore(historyURL)
                    let migraineLog = Container.migraineLogFileStore(logURL)
                    Container.pressureHistoryStore.register { historyStore }
                    Container.migraineLogStore.register { migraineLog }
                    let started = SingleValueSubject<PressureReadings.Continuation>()
                    let barometerService = MockBarometerService()
                    given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                    Container.barometerService.register { barometerService }
                    let locationService = MockLocationService()
                    given(locationService).currentLocation().willProduce {
                        DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
                    }
                    Container.locationService.register { locationService }
                    Container.weatherForecastService.register { MockWeatherForecastService() }
                    // Not asked yet, so loading the screen writes nothing to Health.
                    let healthService = MockHealthService()
                    given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                    Container.healthService.register { healthService }
                    Container.healthWriteQueue.useProduction()
                    Container.unkeptMigraines.useProduction()
                    Container.pendingHealthRemovals.useProduction()
                    Container.lostMigraines.useProduction()
                    let clock = MockWallClock()
                    given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_500))
                    Container.migraineLogClock.register { clock }
                    Container.homeClock.register { AnyClock(TestClock()) }
                    Container.homeModel.useProduction()
                    let defaults = try #require(UserDefaults(suiteName: "HomeViewStartOverFileStoreTests.\(UUID().uuidString)"))
                    Container.homeDefaults.register { defaults }
                    // The risk is worked out apart from what this test pins, so it never arrives.
                    let riskService = MockMigraineRiskService()
                    given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                    Container.migraineRiskService.register { riskService }
                    // No iCloud account: no key is coming.
                    let keySharing = MockDataKeySharing()
                    given(keySharing).run().willProduce { DeferredTask { KeySharingOutcome.localOnly }.eraseToAnyUnitOfWork() }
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
                        continuation.yield(firstReading)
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
                            until: (try? await inspection.inspect { view in _ = try view.find(text: "A new history has started") }) != nil,
                            timeout: .seconds(5)
                        )

                        continuation.yield(laterReading)
                        try await wait(until: (try? await historyStore.readings(in: everything).execute()) == expectedReadings, timeout: .seconds(5))
                        try await sut.inspection.inspect { view in
                            try view.find(button: "I have a migraine").tap()
                        }
                        try await wait(
                            until: (try? await migraineLog.entries(in: everything).execute())?.count == expectedEntryCount,
                            timeout: .seconds(5)
                        )
                    }
                    actualReadings = try await historyStore.readings(in: everything).execute()
                    actualEntryCount = try await migraineLog.entries(in: everything).execute().count
                }
            }

            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { relaunched }
                actualReadingsAfterRelaunch = try await Container.pressureHistoryFileStore(historyURL).readings(in: everything).execute()
                actualEntryCountAfterRelaunch = try await Container.migraineLogFileStore(logURL).entries(in: everything).execute().count
            }
        }

        #expect(actualReadings == expectedReadings)
        #expect(actualEntryCount == expectedEntryCount)
        #expect(actualReadingsAfterRelaunch == expectedReadings)
        #expect(actualEntryCountAfterRelaunch == expectedEntryCount)
        verify(reader).makeDataKey(for: .value(.background)).called(.never)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}
