import DependencyInjection
import Foundation
import Testing
@testable import PressureUnits

// Each test keeps its preference in a defaults suite of its own, named after it and made unique to
// the run, registered on the preference's defaults seam, and removed when the test ends: defaults
// are shared by every process on the Mac, so a fixed name would let a parallel run of the same tests
// (two checkouts, or `just mutate`) clear or overwrite this one's pick. No test reads another's pick
// or the machine's own defaults. A test that reads the picks as they are made bounds its wait.
@Suite(.timeLimit(.minutes(1)))
struct TemperatureUnitPreferenceTests {
    // The region read as the preference reads it, so the test holds on a Mac in any region.
    @Test func aPersonWhoHasNotPickedAUnitSeesTheUnitOfTheirRegion() throws {
        let suiteName = "TemperatureUnitPreferenceTests.notPicked.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        withTestContainer {
            Container.temperatureUnitDefaults.register { defaults }
            Container.temperatureUnitPreference.useProduction()
            let sut = Container.temperatureUnitPreference()
            let expected = TemperatureUnit(region: .autoupdatingCurrent)

            let actual = sut.unit

            #expect(actual == expected)
        }
    }

    @Test(arguments: TemperatureUnit.allCases)
    func theUnitSetIsTheUnitRead(unit: TemperatureUnit) throws {
        let suiteName = "TemperatureUnitPreferenceTests.setThenRead.\(unit.rawValue).\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        withTestContainer {
            Container.temperatureUnitDefaults.register { defaults }
            Container.temperatureUnitPreference.useProduction()
            let sut = Container.temperatureUnitPreference()
            let expected = unit

            sut.setUnit(unit)

            let actual = sut.unit
            #expect(actual == expected)
        }
    }

    @Test func theLatestPickWins() throws {
        let suiteName = "TemperatureUnitPreferenceTests.latestPick.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        withTestContainer {
            Container.temperatureUnitDefaults.register { defaults }
            Container.temperatureUnitPreference.useProduction()
            let sut = Container.temperatureUnitPreference()
            let expected = TemperatureUnit.fahrenheit

            sut.setUnit(.celsius)
            sut.setUnit(.fahrenheit)

            let actual = sut.unit
            #expect(actual == expected)
        }
    }

    // The fresh preference reads through defaults opened afresh on the same suite, as the next
    // launch opens them.
    @Test func aFreshPreferenceOnTheSameDefaultsReadsThePick() throws {
        let suiteName = "TemperatureUnitPreferenceTests.freshPreference.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let reopened = try #require(UserDefaults(suiteName: suiteName))
        withTestContainer {
            Container.temperatureUnitDefaults.register { defaults }
            Container.temperatureUnitPreference.useProduction()
            Container.temperatureUnitPreference().setUnit(.celsius)
            Container.temperatureUnitDefaults.register { reopened }
            // Made directly: the factory caches the first preference, which holds the first defaults.
            let sut = _TemperatureUnitPreference()
            let expected = TemperatureUnit.celsius

            let actual = sut.unit

            #expect(actual == expected)
        }
    }

    // The key is what earlier launches wrote under; renaming it would lose every person's pick.
    @Test func aPickKeptUnderPressureUnitIsRead() throws {
        let suiteName = "TemperatureUnitPreferenceTests.key.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set("celsius", forKey: "temperatureUnit")
        withTestContainer {
            Container.temperatureUnitDefaults.register { defaults }
            Container.temperatureUnitPreference.useProduction()
            let sut = Container.temperatureUnitPreference()
            let expected = TemperatureUnit.celsius

            let actual = sut.unit

            #expect(actual == expected)
        }
    }

    @Test(arguments: ["kelvin", "", "CELSIUS"])
    func aKeptValueThatIsNoUnitCountsAsNoPick(stored: String) throws {
        let suiteName = "TemperatureUnitPreferenceTests.unknown.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(stored, forKey: "temperatureUnit")
        withTestContainer {
            Container.temperatureUnitDefaults.register { defaults }
            Container.temperatureUnitPreference.useProduction()
            let sut = Container.temperatureUnitPreference()
            let expected = TemperatureUnit(region: .autoupdatingCurrent)

            let actual = sut.unit

            #expect(actual == expected)
        }
    }

    @Test func aKeptValueThatIsNotAStringCountsAsNoPick() throws {
        let suiteName = "TemperatureUnitPreferenceTests.notAString.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(Data([0x01]), forKey: "temperatureUnit")
        withTestContainer {
            Container.temperatureUnitDefaults.register { defaults }
            Container.temperatureUnitPreference.useProduction()
            let sut = Container.temperatureUnitPreference()
            let expected = TemperatureUnit(region: .autoupdatingCurrent)

            let actual = sut.unit

            #expect(actual == expected)
        }
    }

    @Test func aPickReachesAReaderOfTheUpdatesAtOnce() async throws {
        let suiteName = "TemperatureUnitPreferenceTests.update.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        await withTestContainer {
            Container.temperatureUnitDefaults.register { defaults }
            Container.temperatureUnitPreference.useProduction()
            let sut = Container.temperatureUnitPreference()
            var updates = sut.unitUpdates().makeAsyncIterator()
            let expected = TemperatureUnit.celsius

            sut.setUnit(.celsius)

            let actual = await updates.next()
            #expect(actual == expected)
        }
    }

    // The settings screen sets the unit through the preference it resolves, and whatever reads the
    // picks through one it resolves apart.
    @Test func aPickThroughOneResolutionReachesTheUpdatesOfAnother() async throws {
        let suiteName = "TemperatureUnitPreferenceTests.shared.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        await withTestContainer {
            Container.temperatureUnitDefaults.register { defaults }
            Container.temperatureUnitPreference.useProduction()
            let sut = Container.temperatureUnitPreference()
            var updates = sut.unitUpdates().makeAsyncIterator()
            let settings = Container.temperatureUnitPreference()
            let expected = TemperatureUnit.celsius

            settings.setUnit(.celsius)

            let actual = await updates.next()
            #expect(actual == expected)
        }
    }

    @Test func aPickMadeBeforeTheUpdatesWereAskedForDoesNotArrive() async throws {
        let suiteName = "TemperatureUnitPreferenceTests.earlier.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        await withTestContainer {
            Container.temperatureUnitDefaults.register { defaults }
            Container.temperatureUnitPreference.useProduction()
            let sut = Container.temperatureUnitPreference()
            sut.setUnit(.celsius)
            var updates = sut.unitUpdates().makeAsyncIterator()
            let expected = TemperatureUnit.fahrenheit

            sut.setUnit(.fahrenheit)

            let actual = await updates.next()
            #expect(actual == expected)
        }
    }

    @Test func theSameUnitPickedAgainArrivesAgain() async throws {
        let suiteName = "TemperatureUnitPreferenceTests.again.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        await withTestContainer {
            Container.temperatureUnitDefaults.register { defaults }
            Container.temperatureUnitPreference.useProduction()
            let sut = Container.temperatureUnitPreference()
            var updates = sut.unitUpdates().makeAsyncIterator()
            let expected: [TemperatureUnit?] = [.celsius, .celsius]

            sut.setUnit(.celsius)
            sut.setUnit(.celsius)

            let first = await updates.next()
            let second = await updates.next()
            let actual = [first, second]
            #expect(actual == expected)
        }
    }

    @Test func theAppsPreferenceIsKeptInItsStandardDefaults() {
        withTestContainer {
            Container.temperatureUnitDefaults.useProduction()
            let expected = UserDefaults.standard

            let actual = Container.temperatureUnitDefaults()

            #expect(actual === expected)
        }
    }
}
