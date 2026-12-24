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
    @Test func thereIsNoAnonymousIDWhileThePersonDoesntShareAndOneOnceTheyOptIn() async throws {
        let suiteName = "AnalyticsClientAnonymousIDTests.optIn.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        var before: UUID?
        var after: UUID?
        var timeline: AnonymousIDTimeline?
        await withTestContainer {
            Container.analyticsDefaults.register { defaults }
            Container.analyticsDestination.register { MockAnalyticsDestination() }
            Container.analyticsServerDestination.register { MockAnalyticsDestination() }
            Container.analyticsRecordStore.register { nil }
            Container.analyticsClient.useProduction()
            let sut = Container.analyticsClient()

            before = sut.anonymousID
            sut.setGranted(true)
            after = sut.anonymousID
            timeline = AnonymousIDStore().timeline
            await sut.finish()
        }

        #expect(before == nil)
        #expect(after != nil)
        #expect(timeline?.current == after)
        #expect(timeline?.periods.count == 1)
    }

    @Test func startingANewAnonymousIDWhileSharingReplacesItForEventsTrackedFromThen() async throws {
        let suiteName = "AnalyticsClientAnonymousIDTests.new.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(true, forKey: "usageAnalyticsGranted")
        var first: UUID?
        var next: UUID?
        var timeline: AnonymousIDTimeline?
        await withTestContainer {
            Container.analyticsDefaults.register { defaults }
            Container.analyticsDestination.register { MockAnalyticsDestination() }
            Container.analyticsServerDestination.register { MockAnalyticsDestination() }
            Container.analyticsRecordStore.register { nil }
            Container.analyticsClient.useProduction()
            let sut = Container.analyticsClient()
            first = sut.anonymousID

            sut.startNewAnonymousID()

            next = sut.anonymousID
            timeline = AnonymousIDStore().timeline
            await sut.finish()
        }

        #expect(first != nil)
        #expect(next != nil)
        #expect(next != first)
        #expect(timeline?.periods.map(\.id) == [first, next])
        #expect(timeline?.periods.last?.earlierIDEnded == timeline?.periods.last?.start)
    }

    @Test func startingANewAnonymousIDWhileThePersonDoesntShareChangesNothing() async throws {
        let suiteName = "AnalyticsClientAnonymousIDTests.newWhileOff.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        var actual: UUID?
        var timeline: AnonymousIDTimeline?
        await withTestContainer {
            Container.analyticsDefaults.register { defaults }
            Container.analyticsDestination.register { MockAnalyticsDestination() }
            Container.analyticsServerDestination.register { MockAnalyticsDestination() }
            Container.analyticsRecordStore.register { nil }
            Container.analyticsClient.useProduction()
            let sut = Container.analyticsClient()

            sut.startNewAnonymousID()

            actual = sut.anonymousID
            timeline = AnonymousIDStore().timeline
            await sut.finish()
        }

        #expect(actual == nil)
        #expect(timeline == AnonymousIDTimeline())
    }

    @Test func optingOutGivesUpTheAnonymousIDAndOptingInAgainDrawsAnother() async throws {
        let suiteName = "AnalyticsClientAnonymousIDTests.optOut.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        var first: UUID?
        var whileOff: UUID?
        var again: UUID?
        var timeline: AnonymousIDTimeline?
        await withTestContainer {
            Container.analyticsDefaults.register { defaults }
            Container.analyticsDestination.register { MockAnalyticsDestination() }
            Container.analyticsServerDestination.register { MockAnalyticsDestination() }
            Container.analyticsRecordStore.register { nil }
            Container.analyticsClient.useProduction()
            let sut = Container.analyticsClient()
            sut.setGranted(true)
            first = sut.anonymousID

            sut.setGranted(false)
            whileOff = sut.anonymousID
            sut.setGranted(true)

            again = sut.anonymousID
            timeline = AnonymousIDStore().timeline
            await sut.finish()
        }

        let periods = try #require(timeline?.periods)
        #expect(first != nil)
        #expect(whileOff == nil)
        #expect(again != nil)
        #expect(again != first)
        #expect(periods.map(\.id) == [first, nil, again])
        #expect(periods.last?.earlierIDEnded == periods[1].start)
    }

    // An earlier version kept one identifier, which every event it sent went under.
    @Test func theIdentifierAnEarlierVersionKeptCoversEveryRecordTrackedBefore() async throws {
        let suiteName = "AnalyticsClientAnonymousIDTests.earlier.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(true, forKey: "usageAnalyticsGranted")
        defaults.set("8B1E2D44-5F3A-4C6B-9D7E-0A1B2C3D4E5F", forKey: "usageAnalyticsAnonymousID")
        let expected = try #require(UUID(uuidString: "8B1E2D44-5F3A-4C6B-9D7E-0A1B2C3D4E5F"))
        var actual: UUID?
        var timeline: AnonymousIDTimeline?
        await withTestContainer {
            Container.analyticsDefaults.register { defaults }
            Container.analyticsDestination.register { MockAnalyticsDestination() }
            Container.analyticsServerDestination.register { MockAnalyticsDestination() }
            Container.analyticsRecordStore.register { nil }
            Container.analyticsClient.useProduction()
            let sut = Container.analyticsClient()

            actual = sut.anonymousID
            timeline = AnonymousIDStore().timeline
            await sut.finish()
        }

        #expect(actual == expected)
        #expect(timeline?.period(at: Date(timeIntervalSince1970: 0))?.id == expected)
        #expect(timeline?.periods.count == 1)
        #expect(defaults.string(forKey: "usageAnalyticsAnonymousID") == nil)
    }

    // The choice and the identifiers are two defaults writes; whichever way a launch finds them out
    // of step, the choice decides.
    @Test(arguments: [true, false])
    func atLaunchTheIdentifierFollowsTheChoiceKept(granted: Bool) async throws {
        let suiteName = "AnalyticsClientAnonymousIDTests.launch.\(granted).\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let kept = try #require(UUID(uuidString: "8B1E2D44-5F3A-4C6B-9D7E-0A1B2C3D4E5F"))
        defaults.set(granted, forKey: "usageAnalyticsGranted")
        let keptTimeline = granted
            ? AnonymousIDTimeline().starting(kept, at: Date(timeIntervalSince1970: 100)).starting(nil, at: Date(timeIntervalSince1970: 200))
            : AnonymousIDTimeline().starting(kept, at: Date(timeIntervalSince1970: 100))
        defaults.set(try JSONEncoder().encode(keptTimeline), forKey: "usageAnalyticsAnonymousIDs")
        var actual: UUID?
        var timeline: AnonymousIDTimeline?
        await withTestContainer {
            Container.analyticsDefaults.register { defaults }
            Container.analyticsDestination.register { MockAnalyticsDestination() }
            Container.analyticsServerDestination.register { MockAnalyticsDestination() }
            Container.analyticsRecordStore.register { nil }
            Container.analyticsClient.useProduction()
            let sut = Container.analyticsClient()

            actual = sut.anonymousID
            timeline = AnonymousIDStore().timeline
            await sut.finish()
        }

        #expect((actual != nil) == granted)
        #expect(actual != kept)
        #expect(timeline?.periods.count == keptTimeline.periods.count + 1)
        #expect(timeline?.periods.dropLast().map(\.id) == keptTimeline.periods.map(\.id))
    }
}
