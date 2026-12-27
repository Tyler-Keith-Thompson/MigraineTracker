@testable import OptionalFeatures
import DependencyInjection
import Foundation
import Testing

// Each test keeps the picks in a defaults suite of its own, named after it and made unique to the
// run, registered on the preference's defaults seam, and removed when the test ends: defaults are
// shared by every process on the Mac, so a fixed name would let a parallel run of the same tests
// clear or overwrite this one's. A test that reads the changes as they are made bounds its wait.
@Suite(.timeLimit(.minutes(1)))
struct OptionalFeaturePreferenceTests {
    @Test func everyFeatureIsOffUntilThePersonTurnsItOn() throws {
        let suiteName = "OptionalFeaturePreferenceTests.unset.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        withTestContainer {
            Container.optionalFeatureDefaults.register { defaults }
            Container.optionalFeaturePreference.useProduction()
            let sut = Container.optionalFeaturePreference()
            let expected: Set<OptionalFeature> = []

            let actual = sut.turnedOn

            #expect(actual == expected)
        }
    }

    @Test func aFeatureTurnedOnIsOn() throws {
        let suiteName = "OptionalFeaturePreferenceTests.on.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        withTestContainer {
            Container.optionalFeatureDefaults.register { defaults }
            Container.optionalFeaturePreference.useProduction()
            let sut = Container.optionalFeaturePreference()
            let expected: Set<OptionalFeature> = [.allWeatherChart]

            sut.turnOn(.allWeatherChart)

            let actual = sut.turnedOn
            #expect(actual == expected)
        }
    }

    @Test func aFeatureTurnedBackOffIsOff() throws {
        let suiteName = "OptionalFeaturePreferenceTests.backOff.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        withTestContainer {
            Container.optionalFeatureDefaults.register { defaults }
            Container.optionalFeaturePreference.useProduction()
            let sut = Container.optionalFeaturePreference()
            sut.turnOn(.allWeatherChart)
            let expected: Set<OptionalFeature> = []

            sut.turnOff(.allWeatherChart)

            let actual = sut.turnedOn
            #expect(actual == expected)
        }
    }

    // The fresh preference reads through defaults opened afresh on the same suite, as the next
    // launch opens them.
    @Test func aFreshPreferenceOnTheSameDefaultsReadsTheFeatureTurnedOn() throws {
        let suiteName = "OptionalFeaturePreferenceTests.fresh.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let reopened = try #require(UserDefaults(suiteName: suiteName))
        withTestContainer {
            Container.optionalFeatureDefaults.register { defaults }
            Container.optionalFeaturePreference.useProduction()
            Container.optionalFeaturePreference().turnOn(.allWeatherChart)
            Container.optionalFeatureDefaults.register { reopened }
            // Made directly: the factory caches the first preference, which holds the first defaults.
            let sut = _OptionalFeaturePreference()
            let expected: Set<OptionalFeature> = [.allWeatherChart]

            let actual = sut.turnedOn

            #expect(actual == expected)
        }
    }

    // The key is what earlier launches wrote under; renaming it would turn the feature off for every
    // person who turned it on.
    @Test func aPickKeptUnderTheFeaturesOwnKeyIsRead() throws {
        let suiteName = "OptionalFeaturePreferenceTests.key.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        withTestContainer {
            Container.optionalFeatureDefaults.register { defaults }
            Container.optionalFeaturePreference.useProduction()
            defaults.set(true, forKey: "optionalFeature.allWeatherChart")
            let sut = Container.optionalFeaturePreference()
            let expected: Set<OptionalFeature> = [.allWeatherChart]

            let actual = sut.turnedOn

            #expect(actual == expected)
        }
    }

    @Test func aPickOfAFeatureThisVersionDoesNotHaveTurnsNothingOn() throws {
        let suiteName = "OptionalFeaturePreferenceTests.unknown.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        withTestContainer {
            Container.optionalFeatureDefaults.register { defaults }
            Container.optionalFeaturePreference.useProduction()
            defaults.set(true, forKey: "optionalFeature.sinceRemoved")
            let sut = Container.optionalFeaturePreference()
            let expected: Set<OptionalFeature> = []

            let actual = sut.turnedOn

            #expect(actual == expected)
        }
    }

    @Test func eachChangeReachesAReaderOfTheUpdatesInOrder() async throws {
        let suiteName = "OptionalFeaturePreferenceTests.updates.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        await withTestContainer {
            Container.optionalFeatureDefaults.register { defaults }
            Container.optionalFeaturePreference.useProduction()
            let sut = Container.optionalFeaturePreference()
            var updates = sut.updates().makeAsyncIterator()
            let expected: [Set<OptionalFeature>?] = [[.allWeatherChart], []]

            sut.turnOn(.allWeatherChart)
            sut.turnOff(.allWeatherChart)

            let first = await updates.next()
            let second = await updates.next()
            let actual = [first, second]
            #expect(actual == expected)
        }
    }

    // Settings turns a feature on through the preference it resolves, and whatever reads the changes
    // through one it resolves apart.
    @Test func aChangeThroughOneResolutionReachesTheUpdatesOfAnother() async throws {
        let suiteName = "OptionalFeaturePreferenceTests.shared.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        await withTestContainer {
            Container.optionalFeatureDefaults.register { defaults }
            Container.optionalFeaturePreference.useProduction()
            let sut = Container.optionalFeaturePreference()
            var updates = sut.updates().makeAsyncIterator()
            let settings = Container.optionalFeaturePreference()
            let expected: Set<OptionalFeature> = [.allWeatherChart]

            settings.turnOn(.allWeatherChart)

            let actual = await updates.next()
            #expect(actual == expected)
        }
    }

    @Test func aChangeMadeBeforeTheUpdatesWereAskedForDoesNotArrive() async throws {
        let suiteName = "OptionalFeaturePreferenceTests.earlier.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        await withTestContainer {
            Container.optionalFeatureDefaults.register { defaults }
            Container.optionalFeaturePreference.useProduction()
            let sut = Container.optionalFeaturePreference()
            sut.turnOn(.allWeatherChart)
            var updates = sut.updates().makeAsyncIterator()
            let expected: Set<OptionalFeature> = []

            sut.turnOff(.allWeatherChart)

            let actual = await updates.next()
            #expect(actual == expected)
        }
    }
}
