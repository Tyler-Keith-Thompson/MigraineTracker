import Afluent
import DependencyInjection
import Events
import Foundation
import Mockable
import Synchronization
import Testing
import Trackers
@testable import UsageAnalytics

// The real client against a mocked destination, each test with a defaults suite of its own, named
// after it and made unique to the run, removed when the test ends: defaults are shared by every
// process on the Mac, so a fixed name would let a parallel run (two checkouts, or `just mutate`)
// change this one's choice. The client delivers on a task of its own, so each test reads what the
// destination received only once `finish()` has delivered everything.
@Suite(.timeLimit(.minutes(1)))
struct AnalyticsClientConsentTests {
    @Test func usageAnalyticsIsOffOnAFirstLaunchAndNothingReachesTheDestination() async throws {
        let suiteName = "AnalyticsClientConsentTests.firstLaunch.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        await withTestContainer {
            let destination = MockAnalyticsDestination()
            Container.analyticsDefaults.register { defaults }
            Container.analyticsDestination.register { destination }
            Container.analyticsServerDestination.useProduction()
            Container.analyticsRecordStore.register { nil }
            Container.analyticsClient.useProduction()
            let sut = Container.analyticsClient()

            let actualGranted = sut.isGranted
            sut.tracker.track(SyncSwitched(enabled: true))
            sut.tracker.track(PressureUnitPicked(unit: .hectopascals))
            await sut.finish()

            #expect(actualGranted == false)
            verify(destination).receive(.any).called(.never)
        }
    }

    @Test func anEventTrackedBeforeThePersonOptsInIsNeverDeliveredAndOnesAfterAreInOrder() async throws {
        let suiteName = "AnalyticsClientConsentTests.optIn.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        await withTestContainer {
            let received = Mutex<[String]>([])
            let destination = MockAnalyticsDestination()
            given(destination).receive(.any).willProduce { batch in
                received.withLock { $0 += batch.map(\.name) }
                return DeferredTask {}
            }
            Container.analyticsDefaults.register { defaults }
            Container.analyticsDestination.register { destination }
            Container.analyticsServerDestination.useProduction()
            Container.analyticsRecordStore.register { nil }
            Container.analyticsClient.useProduction()
            let sut = Container.analyticsClient()
            // The session the pick began ends as the person opts in, while sharing is still off, so
            // its start and end are dropped with the pick, and the events after go in a new one.
            let expected = ["SessionStarted", "temperature_unit_picked", "sync_switched"]

            sut.tracker.track(PressureUnitPicked(unit: .hectopascals))
            sut.setGranted(true)
            sut.tracker.track(TemperatureUnitPicked(unit: .celsius))
            sut.tracker.track(SyncSwitched(enabled: false))
            await sut.finish()

            let actual = received.withLock { $0 }
            #expect(actual == expected)
            #expect(sut.isGranted)
        }
    }

    @Test func afterThePersonOptsOutNothingTrackedReachesTheDestination() async throws {
        let suiteName = "AnalyticsClientConsentTests.optOut.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(true, forKey: "usageAnalyticsGranted")
        try await withTestContainer {
            let received = Mutex<[String]>([])
            let pickDelivered = SingleValueSubject<Void>()
            let destination = MockAnalyticsDestination()
            given(destination).receive(.any).willProduce { batch in
                received.withLock { $0 += batch.map(\.name) }
                if batch.contains(where: { $0.event is PressureUnitPicked }) {
                    try? pickDelivered.send()
                }
                return DeferredTask {}
            }
            Container.analyticsDefaults.register { defaults }
            Container.analyticsDestination.register { destination }
            Container.analyticsServerDestination.useProduction()
            Container.analyticsRecordStore.register { nil }
            Container.analyticsClient.useProduction()
            let sut = Container.analyticsClient()
            let expected = ["SessionStarted", "pressure_unit_picked"]

            sut.tracker.track(PressureUnitPicked(unit: .inchesOfMercury))
            try await pickDelivered.execute()
            sut.setGranted(false)
            sut.tracker.track(SyncSwitched(enabled: true))
            sut.tracker.track(OnboardingEnded(outcome: .finished, pageCount: 12))
            await sut.finish()

            let actual = received.withLock { $0 }
            #expect(actual == expected)
            #expect(sut.isGranted == false)
        }
    }

    @Test func anEventLetThroughBeforeThePersonOptsOutIsNeverDeliveredEvenOnceTheyOptInAgain() async throws {
        let suiteName = "AnalyticsClientConsentTests.optOutAndIn.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(true, forKey: "usageAnalyticsGranted")
        try await withTestContainer {
            let received = Mutex<[String]>([])
            let pickArrived = SingleValueSubject<Void>()
            let releasePick = SingleValueSubject<Void>()
            let destination = MockAnalyticsDestination()
            // The pick is held at the destination while the person opts out and in again, so the
            // sync switch, which consent let through before, waits behind it, undelivered.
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
            Container.analyticsRecordStore.register { nil }
            Container.analyticsClient.useProduction()
            let sut = Container.analyticsClient()
            // Opting in again starts a new session, whose start comes before the onboarding's end.
            let expected = ["SessionStarted", "pressure_unit_picked", "SessionStarted", "onboarding_ended"]

            sut.tracker.track(PressureUnitPicked(unit: .hectopascals))
            try await pickArrived.execute()
            sut.tracker.track(SyncSwitched(enabled: true))
            await sut.tracker.flush()
            sut.setGranted(false)
            sut.setGranted(true)
            try? releasePick.send()
            sut.tracker.track(OnboardingEnded(outcome: .finished, pageCount: 12))
            await sut.finish()

            let actual = received.withLock { $0 }
            #expect(actual == expected)
            #expect(sut.isGranted)
        }
    }

    @Test func concurrentChoicesLeaveTheChoiceKeptAndTheOneTrackedByAlike() async throws {
        let suiteName = "AnalyticsClientConsentTests.concurrent.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        await withTestContainer {
            let received = Mutex<[String]>([])
            let destination = MockAnalyticsDestination()
            given(destination).receive(.any).willProduce { batch in
                received.withLock { $0 += batch.map(\.name) }
                return DeferredTask {}
            }
            Container.analyticsDefaults.register { defaults }
            Container.analyticsDestination.register { destination }
            Container.analyticsServerDestination.useProduction()
            Container.analyticsRecordStore.register { nil }
            Container.analyticsClient.useProduction()
            let sut = Container.analyticsClient()

            await withTaskGroup(of: Void.self) { group in
                for index in 0 ..< 64 {
                    group.addTask { sut.setGranted(index.isMultiple(of: 2)) }
                }
            }
            let actualGranted = sut.isGranted
            sut.tracker.track(SyncSwitched(enabled: true))
            await sut.finish()

            let actualDelivered = received.withLock { $0.contains("sync_switched") }
            #expect(actualDelivered == actualGranted)
        }
    }

    @Test(arguments: [true, false])
    func thePersonsChoiceIsKeptForTheLaunchesAfter(granted: Bool) async throws {
        let suiteName = "AnalyticsClientConsentTests.kept.\(granted).\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(!granted, forKey: "usageAnalyticsGranted")
        await withTestContainer {
            let destination = MockAnalyticsDestination()
            given(destination).receive(.any).willProduce { _ in DeferredTask {} }
            Container.analyticsDefaults.register { defaults }
            Container.analyticsDestination.register { destination }
            Container.analyticsServerDestination.useProduction()
            Container.analyticsRecordStore.register { nil }
            Container.analyticsClient.useProduction()
            let earlier = Container.analyticsClient()
            earlier.setGranted(granted)
            await earlier.finish()
        }
        await withTestContainer {
            let destination = MockAnalyticsDestination()
            given(destination).receive(.any).willProduce { _ in DeferredTask {} }
            Container.analyticsDefaults.register { defaults }
            Container.analyticsDestination.register { destination }
            Container.analyticsServerDestination.useProduction()
            Container.analyticsRecordStore.register { nil }
            Container.analyticsClient.useProduction()
            let sut = Container.analyticsClient()

            let actual = sut.isGranted
            sut.tracker.track(SyncSwitched(enabled: true))
            await sut.finish()

            #expect(actual == granted)
            verify(destination).receive(.any).called(granted ? .atLeastOnce : .never)
        }
    }

    @Test func everyConsentCategoryIsDecidedAndOnlyAnalyticsIsEverGranted() {
        let expectedGranted: [ConsentCategory: ConsentStatus] = [
            .analytics: .granted, .advertising: .denied, .functional: .denied, .personalization: .denied
        ]
        let expectedRefused: [ConsentCategory: ConsentStatus] = [
            .analytics: .denied, .advertising: .denied, .functional: .denied, .personalization: .denied
        ]

        let actualGranted = _AnalyticsClient.statuses(granted: true)
        let actualRefused = _AnalyticsClient.statuses(granted: false)

        #expect(actualGranted == expectedGranted)
        #expect(actualRefused == expectedRefused)
    }
}
