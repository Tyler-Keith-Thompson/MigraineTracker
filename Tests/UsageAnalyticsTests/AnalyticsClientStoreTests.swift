import Afluent
import DependencyInjection
import Events
import Foundation
import Mockable
import Persistence
import Synchronization
import SystemPackage
import Testing
import Trackers
@testable import UsageAnalytics

// The real client over a real store on disk, in a directory of the test's own under the temporary
// directory, removed when the test ends, against a mocked destination: what the store keeps is
// read from the directory itself.
@Suite(.timeLimit(.minutes(1)))
struct AnalyticsClientStoreTests {
    @Test func withUsageAnalyticsOffNothingIsWrittenToTheDisk() async throws {
        let suiteName = "AnalyticsClientStoreTests.off.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let directory = FileManager.default.temporaryDirectory.appending(path: "AnalyticsClientStoreTests.off.\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try SegmentStore(directory: FilePath(directory.path(percentEncoded: false)))
        try await withTestContainer {
            let destination = MockAnalyticsDestination()
            Container.analyticsDefaults.register { defaults }
            Container.analyticsDestination.register { destination }
            Container.analyticsServerDestination.useProduction()
            Container.analyticsRecordStore.register { store }
            Container.analyticsClient.useProduction()
            let sut = Container.analyticsClient()
            let expectedFiles: [String] = []

            sut.tracker.track(SyncSwitched(enabled: true))
            sut.tracker.track(OnboardingEnded(outcome: .skipped, pageCount: 12))
            await sut.tracker.flush()
            let actualFiles = try FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))
            await sut.finish()

            #expect(actualFiles == expectedFiles)
            verify(destination).receive(.any).called(.never)
        }
    }

    @Test func optingOutDropsWhatWasRecordedAndNotYetDeliveredAndTheDiskKeepsNone() async throws {
        let suiteName = "AnalyticsClientStoreTests.optOut.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(true, forKey: "usageAnalyticsGranted")
        let directory = FileManager.default.temporaryDirectory.appending(path: "AnalyticsClientStoreTests.optOut.\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try SegmentStore(directory: FilePath(directory.path(percentEncoded: false)))
        try await withTestContainer {
            let received = Mutex<[String]>([])
            let pickArrived = SingleValueSubject<Void>()
            let releasePick = SingleValueSubject<Void>()
            let destination = MockAnalyticsDestination()
            // The pick is held at the destination while the person opts out, so the sync switch,
            // which consent let through and the store wrote, waits behind it, undelivered.
            given(destination).receive(.any).willProduce { batch in
                received.withLock { $0 += batch.map(\.name) }
                guard batch.contains(where: { $0.event is PressureUnitPicked }) else { return DeferredTask {} }
                return DeferredTask {
                    try? pickArrived.send()
                    try await releasePick.execute()
                }
            }
            Container.analyticsDefaults.register { defaults }
            Container.analyticsDestination.register { destination }
            Container.analyticsServerDestination.useProduction()
            Container.analyticsRecordStore.register { store }
            Container.analyticsClient.useProduction()
            let sut = Container.analyticsClient()
            let expectedReceived = ["SessionStarted", "pressure_unit_picked"]
            let expectedFiles: [String] = []

            sut.tracker.track(PressureUnitPicked(unit: .hectopascals))
            try await pickArrived.execute()
            sut.tracker.track(SyncSwitched(enabled: true))
            await sut.tracker.flush()
            let filesWhileWaiting = try FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))
            sut.setGranted(false)
            try releasePick.send()
            await sut.finish()
            let actualFiles = try FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))

            let actualReceived = received.withLock { $0 }
            #expect(filesWhileWaiting.isEmpty == false)
            #expect(actualReceived == expectedReceived)
            #expect(actualFiles == expectedFiles)
            // The session's start and the pick, each alone: the switch, dropped whole, isn't handed
            // on as an empty batch.
            verify(destination).receive(.any).called(2)
        }
    }

    @Test func synchronizingWritesWhatWasTrackedToTheDiskBeforeItIsDelivered() async throws {
        let suiteName = "AnalyticsClientStoreTests.synchronize.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(true, forKey: "usageAnalyticsGranted")
        let directory = FileManager.default.temporaryDirectory.appending(path: "AnalyticsClientStoreTests.synchronize.\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try SegmentStore(directory: FilePath(directory.path(percentEncoded: false)))
        try await withTestContainer {
            let release = SingleValueSubject<Void>()
            let destination = MockAnalyticsDestination()
            // Every batch is held at the destination until the test has read the directory, so
            // nothing is forgotten on the disk before then.
            given(destination).receive(.any).willProduce { _ in
                DeferredTask { try await release.execute() }
            }
            Container.analyticsDefaults.register { defaults }
            Container.analyticsDestination.register { destination }
            Container.analyticsServerDestination.useProduction()
            Container.analyticsRecordStore.register { store }
            Container.analyticsClient.useProduction()
            let sut = Container.analyticsClient()

            sut.tracker.track(SyncSwitched(enabled: true))
            await sut.synchronize()
            let actualFiles = try FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))
            try? release.send()
            await sut.finish()

            #expect(actualFiles.isEmpty == false)
        }
    }

    @Test func withUsageAnalyticsOnEachRecordIsForgottenOnTheDiskOnceDelivered() async throws {
        let suiteName = "AnalyticsClientStoreTests.on.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(true, forKey: "usageAnalyticsGranted")
        let directory = FileManager.default.temporaryDirectory.appending(path: "AnalyticsClientStoreTests.on.\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try SegmentStore(directory: FilePath(directory.path(percentEncoded: false)))
        try await withTestContainer {
            let received = Mutex<[String]>([])
            let destination = MockAnalyticsDestination()
            given(destination).receive(.any).willProduce { batch in
                received.withLock { $0 += batch.map(\.name) }
                return DeferredTask {}
            }
            Container.analyticsDefaults.register { defaults }
            Container.analyticsDestination.register { destination }
            Container.analyticsServerDestination.useProduction()
            Container.analyticsRecordStore.register { store }
            Container.analyticsClient.useProduction()
            let sut = Container.analyticsClient()
            let expectedReceived = ["SessionStarted", "sync_switched", "onboarding_ended"]
            let expectedFiles: [String] = []

            sut.tracker.track(SyncSwitched(enabled: false))
            sut.tracker.track(OnboardingEnded(outcome: .finished, pageCount: 12))
            await sut.finish()
            let actualFiles = try FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))

            let actualReceived = received.withLock { $0 }
            #expect(actualReceived == expectedReceived)
            #expect(actualFiles == expectedFiles)
        }
    }
}
