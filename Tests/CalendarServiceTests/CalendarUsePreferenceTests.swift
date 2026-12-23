@testable import CalendarService
import DependencyInjection
import Foundation
import Testing

// Each test keeps the switch in a defaults suite of its own, named after it and made unique to the
// run, registered on the switch's defaults seam, and removed when the test ends: defaults are shared
// by every process on the Mac, so a fixed name would let a parallel run of the same tests clear or
// overwrite this one's. A test that reads the changes as they are made bounds its wait.
@Suite(.timeLimit(.minutes(1)))
struct CalendarUsePreferenceTests {
    @Test func theCalendarIsUsedUntilThePersonTurnsItOff() throws {
        let suiteName = "CalendarUsePreferenceTests.unset.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        withTestContainer {
            Container.calendarUseDefaults.register { defaults }
            Container.calendarUsePreference.useProduction()
            let sut = Container.calendarUsePreference()

            let actual = sut.isOn

            #expect(actual)
        }
    }

    @Test func turnedOffTheCalendarIsNotUsed() throws {
        let suiteName = "CalendarUsePreferenceTests.off.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        withTestContainer {
            Container.calendarUseDefaults.register { defaults }
            Container.calendarUsePreference.useProduction()
            let sut = Container.calendarUsePreference()

            sut.turnOff()

            let actual = sut.isOn
            #expect(!actual)
        }
    }

    @Test func turnedBackOnTheCalendarIsUsedAgain() throws {
        let suiteName = "CalendarUsePreferenceTests.backOn.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        withTestContainer {
            Container.calendarUseDefaults.register { defaults }
            Container.calendarUsePreference.useProduction()
            let sut = Container.calendarUsePreference()
            sut.turnOff()

            sut.turnOn()

            let actual = sut.isOn
            #expect(actual)
        }
    }

    // The fresh preference reads through defaults opened afresh on the same suite, as the next
    // launch opens them.
    @Test func aFreshPreferenceOnTheSameDefaultsReadsTheSwitchTurnedOff() throws {
        let suiteName = "CalendarUsePreferenceTests.fresh.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let reopened = try #require(UserDefaults(suiteName: suiteName))
        withTestContainer {
            Container.calendarUseDefaults.register { defaults }
            Container.calendarUsePreference.useProduction()
            Container.calendarUsePreference().turnOff()
            Container.calendarUseDefaults.register { reopened }
            // Made directly: the factory caches the first preference, which holds the first defaults.
            let sut = _CalendarUsePreference()

            let actual = sut.isOn

            #expect(!actual)
        }
    }

    // The key is what earlier launches wrote under; renaming it would turn the calendar back on for
    // every person who turned it off.
    @Test func aSwitchKeptUnderCalendarUseIsRead() throws {
        let suiteName = "CalendarUsePreferenceTests.key.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(false, forKey: "calendarUse")
        withTestContainer {
            Container.calendarUseDefaults.register { defaults }
            Container.calendarUsePreference.useProduction()
            let sut = Container.calendarUsePreference()

            let actual = sut.isOn

            #expect(!actual)
        }
    }

    @Test func aKeptValueThatIsNotABoolCountsAsOn() throws {
        let suiteName = "CalendarUsePreferenceTests.notABool.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set("off", forKey: "calendarUse")
        withTestContainer {
            Container.calendarUseDefaults.register { defaults }
            Container.calendarUsePreference.useProduction()
            let sut = Container.calendarUsePreference()

            let actual = sut.isOn

            #expect(actual)
        }
    }

    @Test func eachChangeReachesAReaderOfTheUpdatesInOrder() async throws {
        let suiteName = "CalendarUsePreferenceTests.updates.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        await withTestContainer {
            Container.calendarUseDefaults.register { defaults }
            Container.calendarUsePreference.useProduction()
            let sut = Container.calendarUsePreference()
            var updates = sut.updates().makeAsyncIterator()
            let expected = [false, true]

            sut.turnOff()
            sut.turnOn()

            let first = await updates.next()
            let second = await updates.next()
            let actual = [first, second]
            #expect(actual == expected)
        }
    }

    // Settings turns the switch through the preference it resolves, and whatever reads the changes
    // through one it resolves apart.
    @Test func aChangeThroughOneResolutionReachesTheUpdatesOfAnother() async throws {
        let suiteName = "CalendarUsePreferenceTests.shared.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        await withTestContainer {
            Container.calendarUseDefaults.register { defaults }
            Container.calendarUsePreference.useProduction()
            let sut = Container.calendarUsePreference()
            var updates = sut.updates().makeAsyncIterator()
            let settings = Container.calendarUsePreference()
            let expected = false

            settings.turnOff()

            let actual = await updates.next()
            #expect(actual == expected)
        }
    }

    @Test func aChangeMadeBeforeTheUpdatesWereAskedForDoesNotArrive() async throws {
        let suiteName = "CalendarUsePreferenceTests.earlier.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        await withTestContainer {
            Container.calendarUseDefaults.register { defaults }
            Container.calendarUsePreference.useProduction()
            let sut = Container.calendarUsePreference()
            sut.turnOff()
            var updates = sut.updates().makeAsyncIterator()
            let expected = true

            sut.turnOn()

            let actual = await updates.next()
            #expect(actual == expected)
        }
    }
}
