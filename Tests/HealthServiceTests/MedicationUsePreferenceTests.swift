@testable import HealthService
import DependencyInjection
import Foundation
import Testing

// Each test keeps the switch in a defaults suite of its own, named after it and made unique to the
// run, registered on the switch's defaults seam, and removed when the test ends: defaults are shared
// by every process on the Mac, so a fixed name would let a parallel run of the same tests clear or
// overwrite this one's. A test that reads the changes as they are made bounds its wait.
@Suite(.timeLimit(.minutes(1)))
struct MedicationUsePreferenceTests {
    @Test func theMedicationsAreUsedUntilThePersonTurnsThemOff() throws {
        let suiteName = "MedicationUsePreferenceTests.unset.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        withTestContainer {
            Container.medicationUseDefaults.register { defaults }
            Container.medicationUsePreference.useProduction()
            let sut = Container.medicationUsePreference()

            let actual = sut.isOn

            #expect(actual)
        }
    }

    @Test func turnedOffTheMedicationsAreNotUsed() throws {
        let suiteName = "MedicationUsePreferenceTests.off.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        withTestContainer {
            Container.medicationUseDefaults.register { defaults }
            Container.medicationUsePreference.useProduction()
            let sut = Container.medicationUsePreference()

            sut.turnOff()

            let actual = sut.isOn
            #expect(!actual)
        }
    }

    @Test func turnedBackOnTheMedicationsAreUsedAgain() throws {
        let suiteName = "MedicationUsePreferenceTests.backOn.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        withTestContainer {
            Container.medicationUseDefaults.register { defaults }
            Container.medicationUsePreference.useProduction()
            let sut = Container.medicationUsePreference()
            sut.turnOff()

            sut.turnOn()

            let actual = sut.isOn
            #expect(actual)
        }
    }

    // The fresh preference reads through defaults opened afresh on the same suite, as the next
    // launch opens them.
    @Test func aFreshPreferenceOnTheSameDefaultsReadsTheSwitchTurnedOff() throws {
        let suiteName = "MedicationUsePreferenceTests.fresh.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let reopened = try #require(UserDefaults(suiteName: suiteName))
        withTestContainer {
            Container.medicationUseDefaults.register { defaults }
            Container.medicationUsePreference.useProduction()
            Container.medicationUsePreference().turnOff()
            Container.medicationUseDefaults.register { reopened }
            // Made directly: the factory caches the first preference, which holds the first defaults.
            let sut = _MedicationUsePreference()

            let actual = sut.isOn

            #expect(!actual)
        }
    }

    // The key is what earlier launches wrote under; renaming it would turn the medications back on for
    // every person who turned it off.
    @Test func aSwitchKeptUnderMedicationUseIsRead() throws {
        let suiteName = "MedicationUsePreferenceTests.key.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(false, forKey: "medicationUse")
        withTestContainer {
            Container.medicationUseDefaults.register { defaults }
            Container.medicationUsePreference.useProduction()
            let sut = Container.medicationUsePreference()

            let actual = sut.isOn

            #expect(!actual)
        }
    }

    @Test func aKeptValueThatIsNotABoolCountsAsOn() throws {
        let suiteName = "MedicationUsePreferenceTests.notABool.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set("off", forKey: "medicationUse")
        withTestContainer {
            Container.medicationUseDefaults.register { defaults }
            Container.medicationUsePreference.useProduction()
            let sut = Container.medicationUsePreference()

            let actual = sut.isOn

            #expect(actual)
        }
    }

    @Test func eachChangeReachesAReaderOfTheUpdatesInOrder() async throws {
        let suiteName = "MedicationUsePreferenceTests.updates.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        await withTestContainer {
            Container.medicationUseDefaults.register { defaults }
            Container.medicationUsePreference.useProduction()
            let sut = Container.medicationUsePreference()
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
        let suiteName = "MedicationUsePreferenceTests.shared.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        await withTestContainer {
            Container.medicationUseDefaults.register { defaults }
            Container.medicationUsePreference.useProduction()
            let sut = Container.medicationUsePreference()
            var updates = sut.updates().makeAsyncIterator()
            let settings = Container.medicationUsePreference()
            let expected = false

            settings.turnOff()

            let actual = await updates.next()
            #expect(actual == expected)
        }
    }

    @Test func aChangeMadeBeforeTheUpdatesWereAskedForDoesNotArrive() async throws {
        let suiteName = "MedicationUsePreferenceTests.earlier.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        await withTestContainer {
            Container.medicationUseDefaults.register { defaults }
            Container.medicationUsePreference.useProduction()
            let sut = Container.medicationUsePreference()
            sut.turnOff()
            var updates = sut.updates().makeAsyncIterator()
            let expected = true

            sut.turnOn()

            let actual = await updates.next()
            #expect(actual == expected)
        }
    }
}
