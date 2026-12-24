import Afluent
import DependencyInjection
import Foundation
import Mockable
import Testing
@testable import UsageAnalytics

// The real client over a defaults suite of the test's own, named after it and unique to the run,
// removed when the test ends.
@Suite(.timeLimit(.minutes(1)))
struct AnalyticsClientAnonymousIDTests {
    @Test func theAnonymousIDIsNoneUntilOneIsDrawnThenTheOneDrawn() async throws {
        let suiteName = "AnalyticsClientAnonymousIDTests.drawn.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        var before: UUID?
        var drawn: UUID?
        var after: UUID?
        await withTestContainer {
            Container.analyticsDefaults.register { defaults }
            Container.analyticsDestination.register { MockAnalyticsDestination() }
            Container.analyticsServerDestination.register { MockAnalyticsDestination() }
            Container.analyticsRecordStore.register { nil }
            Container.analyticsClient.useProduction()
            let sut = Container.analyticsClient()

            before = sut.anonymousID
            drawn = AnonymousID().current()
            after = sut.anonymousID
            await sut.finish()
        }

        #expect(before == nil)
        #expect(after == drawn)
    }

    @Test func startingANewAnonymousIDForgetsTheOneKeptSoTheNextIsAnother() async throws {
        let suiteName = "AnalyticsClientAnonymousIDTests.new.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        var forgotten: UUID?
        var first: UUID?
        var next: UUID?
        await withTestContainer {
            Container.analyticsDefaults.register { defaults }
            Container.analyticsDestination.register { MockAnalyticsDestination() }
            Container.analyticsServerDestination.register { MockAnalyticsDestination() }
            Container.analyticsRecordStore.register { nil }
            Container.analyticsClient.useProduction()
            let sut = Container.analyticsClient()
            first = AnonymousID().current()

            sut.startNewAnonymousID()

            forgotten = sut.anonymousID
            next = AnonymousID().current()
            await sut.finish()
        }

        #expect(forgotten == nil)
        #expect(next != nil)
        #expect(next != first)
    }

    @Test func optingOutForgetsTheAnonymousID() async throws {
        let suiteName = "AnalyticsClientAnonymousIDTests.optOut.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        var actual: UUID?
        await withTestContainer {
            Container.analyticsDefaults.register { defaults }
            Container.analyticsDestination.register { MockAnalyticsDestination() }
            Container.analyticsServerDestination.register { MockAnalyticsDestination() }
            Container.analyticsRecordStore.register { nil }
            Container.analyticsClient.useProduction()
            let sut = Container.analyticsClient()
            sut.setGranted(true)
            _ = AnonymousID().current()

            sut.setGranted(false)

            actual = sut.anonymousID
            await sut.finish()
        }

        #expect(actual == nil)
    }
}
