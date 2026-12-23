import DependencyInjection
import Foundation
import MigrainePrediction
import Testing
@testable import MigraineRiskService

// The real preference over a defaults suite of the test's own (named after it and unique to the run).
@Suite
struct QuietHoursPreferenceTests {
    @Test func theQuietHoursAreTenAtNightToEightInTheMorningUntilThePersonPicks() throws {
        let suiteName = "QuietHoursPreferenceTests.standard.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        withTestContainer {
            Container.quietHoursDefaults.register { defaults }
            Container.quietHoursPreference.useProduction()
            let expected = try? QuietHours(start: 22 * 60, end: 8 * 60)

            let actual = Container.quietHoursPreference().quietHours

            #expect(actual == expected)
        }
    }

    @Test func aPickIsReadBack() throws {
        let suiteName = "QuietHoursPreferenceTests.pick.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let expected = try QuietHours(start: 23 * 60, end: 6 * 60 + 30)
        withTestContainer {
            Container.quietHoursDefaults.register { defaults }
            Container.quietHoursPreference.useProduction()

            Container.quietHoursPreference().pick(expected)
            let actual = Container.quietHoursPreference().quietHours

            #expect(actual == expected)
        }
    }

    @Test func noQuietHoursPickedReadBackAsNone() throws {
        let suiteName = "QuietHoursPreferenceTests.none.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        withTestContainer {
            Container.quietHoursDefaults.register { defaults }
            Container.quietHoursPreference.useProduction()

            Container.quietHoursPreference().pick(.none)
            let actual = Container.quietHoursPreference().quietHours

            #expect(actual == .none)
        }
    }

    // A value no version writes, as from a damaged file, reads as the standard hours.
    @Test func aStoredMinuteOutsideTheDayReadsAsTheStandardHours() throws {
        let suiteName = "QuietHoursPreferenceTests.damaged.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(1_440, forKey: "quietHoursStart")
        defaults.set(60, forKey: "quietHoursEnd")
        withTestContainer {
            Container.quietHoursDefaults.register { defaults }
            Container.quietHoursPreference.useProduction()

            let actual = Container.quietHoursPreference().quietHours

            #expect(actual == .standard)
        }
    }

    @Test func aStartWithoutAnEndReadsAsTheStandardHours() throws {
        let suiteName = "QuietHoursPreferenceTests.half.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(60, forKey: "quietHoursStart")
        withTestContainer {
            Container.quietHoursDefaults.register { defaults }
            Container.quietHoursPreference.useProduction()

            let actual = Container.quietHoursPreference().quietHours

            #expect(actual == .standard)
        }
    }
}
