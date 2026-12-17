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
struct PressureUnitPreferenceTests {
    @Test func aPersonWhoHasNotPickedAUnitSeesInchesOfMercury() throws {
        let suiteName = "PressureUnitPreferenceTests.notPicked.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        withTestContainer {
            Container.pressureUnitDefaults.register { defaults }
            Container.pressureUnitPreference.useProduction()
            let sut = Container.pressureUnitPreference()
            let expected = PressureUnit.inchesOfMercury

            let actual = sut.unit

            #expect(actual == expected)
        }
    }

    @Test(arguments: PressureUnit.allCases)
    func theUnitSetIsTheUnitRead(unit: PressureUnit) throws {
        let suiteName = "PressureUnitPreferenceTests.setThenRead.\(unit.rawValue).\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        withTestContainer {
            Container.pressureUnitDefaults.register { defaults }
            Container.pressureUnitPreference.useProduction()
            let sut = Container.pressureUnitPreference()
            let expected = unit

            sut.setUnit(unit)

            let actual = sut.unit
            #expect(actual == expected)
        }
    }

    @Test func theLatestPickWins() throws {
        let suiteName = "PressureUnitPreferenceTests.latestPick.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        withTestContainer {
            Container.pressureUnitDefaults.register { defaults }
            Container.pressureUnitPreference.useProduction()
            let sut = Container.pressureUnitPreference()
            let expected = PressureUnit.inchesOfMercury

            sut.setUnit(.hectopascals)
            sut.setUnit(.inchesOfMercury)

            let actual = sut.unit
            #expect(actual == expected)
        }
    }

    // The fresh preference reads through defaults opened afresh on the same suite, as the next
    // launch opens them.
    @Test func aFreshPreferenceOnTheSameDefaultsReadsThePick() throws {
        let suiteName = "PressureUnitPreferenceTests.freshPreference.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let reopened = try #require(UserDefaults(suiteName: suiteName))
        withTestContainer {
            Container.pressureUnitDefaults.register { defaults }
            Container.pressureUnitPreference.useProduction()
            Container.pressureUnitPreference().setUnit(.hectopascals)
            Container.pressureUnitDefaults.register { reopened }
            // Made directly: the factory caches the first preference, which holds the first defaults.
            let sut = _PressureUnitPreference()
            let expected = PressureUnit.hectopascals

            let actual = sut.unit

            #expect(actual == expected)
        }
    }

    // The key is what earlier launches wrote under; renaming it would lose every person's pick.
    @Test func aPickKeptUnderPressureUnitIsRead() throws {
        let suiteName = "PressureUnitPreferenceTests.key.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set("hectopascals", forKey: "pressureUnit")
        withTestContainer {
            Container.pressureUnitDefaults.register { defaults }
            Container.pressureUnitPreference.useProduction()
            let sut = Container.pressureUnitPreference()
            let expected = PressureUnit.hectopascals

            let actual = sut.unit

            #expect(actual == expected)
        }
    }

    @Test(arguments: ["millibars", "", "HECTOPASCALS"])
    func aKeptValueThatIsNoUnitCountsAsNoPick(stored: String) throws {
        let suiteName = "PressureUnitPreferenceTests.unknown.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(stored, forKey: "pressureUnit")
        withTestContainer {
            Container.pressureUnitDefaults.register { defaults }
            Container.pressureUnitPreference.useProduction()
            let sut = Container.pressureUnitPreference()
            let expected = PressureUnit.inchesOfMercury

            let actual = sut.unit

            #expect(actual == expected)
        }
    }

    @Test func aKeptValueThatIsNotAStringCountsAsNoPick() throws {
        let suiteName = "PressureUnitPreferenceTests.notAString.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(Data([0x01]), forKey: "pressureUnit")
        withTestContainer {
            Container.pressureUnitDefaults.register { defaults }
            Container.pressureUnitPreference.useProduction()
            let sut = Container.pressureUnitPreference()
            let expected = PressureUnit.inchesOfMercury

            let actual = sut.unit

            #expect(actual == expected)
        }
    }

    @Test func aPickReachesAReaderOfTheUpdatesAtOnce() async throws {
        let suiteName = "PressureUnitPreferenceTests.update.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        await withTestContainer {
            Container.pressureUnitDefaults.register { defaults }
            Container.pressureUnitPreference.useProduction()
            let sut = Container.pressureUnitPreference()
            var updates = sut.unitUpdates().makeAsyncIterator()
            let expected = PressureUnit.hectopascals

            sut.setUnit(.hectopascals)

            let actual = await updates.next()
            #expect(actual == expected)
        }
    }

    // The settings screen sets the unit through the preference it resolves, and whatever reads the
    // picks through one it resolves apart.
    @Test func aPickThroughOneResolutionReachesTheUpdatesOfAnother() async throws {
        let suiteName = "PressureUnitPreferenceTests.shared.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        await withTestContainer {
            Container.pressureUnitDefaults.register { defaults }
            Container.pressureUnitPreference.useProduction()
            let sut = Container.pressureUnitPreference()
            var updates = sut.unitUpdates().makeAsyncIterator()
            let settings = Container.pressureUnitPreference()
            let expected = PressureUnit.hectopascals

            settings.setUnit(.hectopascals)

            let actual = await updates.next()
            #expect(actual == expected)
        }
    }

    @Test func aPickMadeBeforeTheUpdatesWereAskedForDoesNotArrive() async throws {
        let suiteName = "PressureUnitPreferenceTests.earlier.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        await withTestContainer {
            Container.pressureUnitDefaults.register { defaults }
            Container.pressureUnitPreference.useProduction()
            let sut = Container.pressureUnitPreference()
            sut.setUnit(.hectopascals)
            var updates = sut.unitUpdates().makeAsyncIterator()
            let expected = PressureUnit.inchesOfMercury

            sut.setUnit(.inchesOfMercury)

            let actual = await updates.next()
            #expect(actual == expected)
        }
    }

    @Test func theSameUnitPickedAgainArrivesAgain() async throws {
        let suiteName = "PressureUnitPreferenceTests.again.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        await withTestContainer {
            Container.pressureUnitDefaults.register { defaults }
            Container.pressureUnitPreference.useProduction()
            let sut = Container.pressureUnitPreference()
            var updates = sut.unitUpdates().makeAsyncIterator()
            let expected: [PressureUnit?] = [.hectopascals, .hectopascals]

            sut.setUnit(.hectopascals)
            sut.setUnit(.hectopascals)

            let first = await updates.next()
            let second = await updates.next()
            let actual = [first, second]
            #expect(actual == expected)
        }
    }

    @Test func theAppsPreferenceIsKeptInItsStandardDefaults() {
        withTestContainer {
            Container.pressureUnitDefaults.useProduction()
            let expected = UserDefaults.standard

            let actual = Container.pressureUnitDefaults()

            #expect(actual === expected)
        }
    }
}
