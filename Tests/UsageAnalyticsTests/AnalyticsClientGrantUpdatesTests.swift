import DependencyInjection
import Foundation
import Mockable
import Testing
@testable import UsageAnalytics

// The real client, each test with a defaults suite of its own made unique to the run, as in
// AnalyticsClientConsentTests. Each stream is made before the choices it follows, and read once
// finish() has ended tracking, which ends it, so the test reads every value without waiting.
@Suite(.timeLimit(.minutes(1)))
struct AnalyticsClientGrantUpdatesTests {
    @Test func grantUpdatesSaysOffOnAFirstLaunchThenEachChangeInOrder() async throws {
        let suiteName = "AnalyticsClientGrantUpdatesTests.changes.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        await withTestContainer {
            Container.analyticsDefaults.register { defaults }
            Container.analyticsDestination.register { MockAnalyticsDestination() }
            Container.analyticsServerDestination.register { MockAnalyticsDestination() }
            Container.analyticsRecordStore.register { nil }
            Container.analyticsClient.useProduction()
            let sut = Container.analyticsClient()
            let updates = sut.grantUpdates()
            let expected = [false, true, false]

            sut.setGranted(true)
            sut.setGranted(false)
            await sut.finish()

            var actual: [Bool] = []
            for await granted in updates {
                actual.append(granted)
            }
            #expect(actual == expected)
        }
    }

    @Test func grantUpdatesSaysOnAtLaunchWhenThePersonOptedInBefore() async throws {
        let suiteName = "AnalyticsClientGrantUpdatesTests.launch.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(true, forKey: _AnalyticsClient.key)
        await withTestContainer {
            Container.analyticsDefaults.register { defaults }
            Container.analyticsDestination.register { MockAnalyticsDestination() }
            Container.analyticsServerDestination.register { MockAnalyticsDestination() }
            Container.analyticsRecordStore.register { nil }
            Container.analyticsClient.useProduction()
            let sut = Container.analyticsClient()
            let updates = sut.grantUpdates()
            let expected = [true]

            await sut.finish()

            var actual: [Bool] = []
            for await granted in updates {
                actual.append(granted)
            }
            #expect(actual == expected)
        }
    }

    @Test func aChoiceThatChangesNothingYieldsNothing() async throws {
        let suiteName = "AnalyticsClientGrantUpdatesTests.unchanged.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        await withTestContainer {
            Container.analyticsDefaults.register { defaults }
            Container.analyticsDestination.register { MockAnalyticsDestination() }
            Container.analyticsServerDestination.register { MockAnalyticsDestination() }
            Container.analyticsRecordStore.register { nil }
            Container.analyticsClient.useProduction()
            let sut = Container.analyticsClient()
            let updates = sut.grantUpdates()
            let expected = [false, true]

            sut.setGranted(false)
            sut.setGranted(true)
            sut.setGranted(true)
            await sut.finish()

            var actual: [Bool] = []
            for await granted in updates {
                actual.append(granted)
            }
            #expect(actual == expected)
        }
    }
}
