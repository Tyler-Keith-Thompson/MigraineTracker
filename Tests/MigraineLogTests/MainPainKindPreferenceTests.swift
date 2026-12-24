import DependencyInjection
import Foundation
import Testing
@testable import MigraineLog

// Each test keeps its preference in a defaults suite of its own, named after it and made unique to
// the run, registered on the preference's defaults seam, and removed when the test ends: defaults
// are shared by every process on the Mac, so a fixed name would let a parallel run of the same tests
// (two checkouts, or `just mutate`) clear or overwrite this one's pick. No test reads another's pick
// or the machine's own defaults. A test that reads the picks as they are made bounds its wait.
@Suite(.timeLimit(.minutes(1)))
struct MainPainKindPreferenceTests {
    @Test func aPersonWhoHasNotPickedAKindLogsMigraines() throws {
        let suiteName = "MainPainKindPreferenceTests.notPicked.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        withTestContainer {
            Container.mainPainKindDefaults.register { defaults }
            Container.mainPainKindPreference.useProduction()
            let sut = Container.mainPainKindPreference()
            let expected = PainKind.migraine

            let actual = sut.kind

            #expect(actual == expected)
        }
    }

    @Test(arguments: [
        PainKind.migraine,
        .headache,
        .jointPain(nil),
        .jointPain(.knees),
        .backPain,
        .other(name: try PainName("Sinus pain"))
    ])
    func theKindSetIsTheKindRead(kind: PainKind) throws {
        let suiteName = "MainPainKindPreferenceTests.setThenRead.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        withTestContainer {
            Container.mainPainKindDefaults.register { defaults }
            Container.mainPainKindPreference.useProduction()
            let sut = Container.mainPainKindPreference()
            let expected = kind

            sut.setKind(kind)

            let actual = sut.kind
            #expect(actual == expected)
        }
    }

    @Test func nothingPickedIsNotAPick() throws {
        let suiteName = "MainPainKindPreferenceTests.noPick.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        withTestContainer {
            Container.mainPainKindDefaults.register { defaults }
            Container.mainPainKindPreference.useProduction()
            let sut = Container.mainPainKindPreference()
            let expected = false

            let actual = sut.isPicked

            #expect(actual == expected)
        }
    }

    // Migraine is the kind read with no pick too, so only the pick itself says it was made.
    @Test(arguments: [PainKind.migraine, .headache])
    func aKindSetIsAPick(kind: PainKind) throws {
        let suiteName = "MainPainKindPreferenceTests.pick.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        withTestContainer {
            Container.mainPainKindDefaults.register { defaults }
            Container.mainPainKindPreference.useProduction()
            let sut = Container.mainPainKindPreference()
            let expected = true

            sut.setKind(kind)

            let actual = sut.isPicked
            #expect(actual == expected)
        }
    }

    @Test func aPickThisVersionCannotReadIsNotAPick() throws {
        let suiteName = "MainPainKindPreferenceTests.unreadablePick.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(Data("not a kind".utf8), forKey: "mainPainKind")
        withTestContainer {
            Container.mainPainKindDefaults.register { defaults }
            Container.mainPainKindPreference.useProduction()
            let sut = Container.mainPainKindPreference()
            let expected = false

            let actual = sut.isPicked

            #expect(actual == expected)
        }
    }

    @Test func theLatestPickWins() throws {
        let suiteName = "MainPainKindPreferenceTests.latestPick.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        withTestContainer {
            Container.mainPainKindDefaults.register { defaults }
            Container.mainPainKindPreference.useProduction()
            let sut = Container.mainPainKindPreference()
            let expected = PainKind.backPain

            sut.setKind(.headache)
            sut.setKind(.backPain)

            let actual = sut.kind
            #expect(actual == expected)
        }
    }

    // The fresh preference reads through defaults opened afresh on the same suite, as the next
    // launch opens them.
    @Test func aFreshPreferenceOnTheSameDefaultsReadsThePick() throws {
        let suiteName = "MainPainKindPreferenceTests.freshPreference.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let reopened = try #require(UserDefaults(suiteName: suiteName))
        withTestContainer {
            Container.mainPainKindDefaults.register { defaults }
            Container.mainPainKindPreference.useProduction()
            Container.mainPainKindPreference().setKind(.jointPain(.hips))
            Container.mainPainKindDefaults.register { reopened }
            // Made directly: the factory caches the first preference, which holds the first defaults.
            let sut = _MainPainKindPreference()
            let expected = PainKind.jointPain(.hips)

            let actual = sut.kind

            #expect(actual == expected)
        }
    }

    // The key and the form are what earlier launches wrote; changing either would lose every
    // person's pick.
    @Test func aPickKeptUnderMainPainKindIsRead() throws {
        let suiteName = "MainPainKindPreferenceTests.key.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(Data(#"{"kind":"headache"}"#.utf8), forKey: "mainPainKind")
        withTestContainer {
            Container.mainPainKindDefaults.register { defaults }
            Container.mainPainKindPreference.useProduction()
            let sut = Container.mainPainKindPreference()
            let expected = PainKind.headache

            let actual = sut.kind

            #expect(actual == expected)
        }
    }

    @Test(arguments: [#"{"kind":"toothache"}"#, "", "headache", #"{"kind":"other","name":""}"#])
    func aKeptValueThatIsNoKindCountsAsNoPick(stored: String) throws {
        let suiteName = "MainPainKindPreferenceTests.unknown.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(Data(stored.utf8), forKey: "mainPainKind")
        withTestContainer {
            Container.mainPainKindDefaults.register { defaults }
            Container.mainPainKindPreference.useProduction()
            let sut = Container.mainPainKindPreference()
            let expected = PainKind.migraine

            let actual = sut.kind

            #expect(actual == expected)
        }
    }

    @Test func aKeptValueThatIsNotDataCountsAsNoPick() throws {
        let suiteName = "MainPainKindPreferenceTests.notData.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set("headache", forKey: "mainPainKind")
        withTestContainer {
            Container.mainPainKindDefaults.register { defaults }
            Container.mainPainKindPreference.useProduction()
            let sut = Container.mainPainKindPreference()
            let expected = PainKind.migraine

            let actual = sut.kind

            #expect(actual == expected)
        }
    }

    @Test func aPickReachesAReaderOfTheUpdatesAtOnce() async throws {
        let suiteName = "MainPainKindPreferenceTests.update.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        await withTestContainer {
            Container.mainPainKindDefaults.register { defaults }
            Container.mainPainKindPreference.useProduction()
            let sut = Container.mainPainKindPreference()
            var updates = sut.kindUpdates().makeAsyncIterator()
            let expected = PainKind.headache

            sut.setKind(.headache)

            let actual = await updates.next()
            #expect(actual == expected)
        }
    }

    // The settings screen sets the kind through the preference it resolves, and whatever reads the
    // picks through one it resolves apart.
    @Test func aPickThroughOneResolutionReachesTheUpdatesOfAnother() async throws {
        let suiteName = "MainPainKindPreferenceTests.shared.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        await withTestContainer {
            Container.mainPainKindDefaults.register { defaults }
            Container.mainPainKindPreference.useProduction()
            let sut = Container.mainPainKindPreference()
            var updates = sut.kindUpdates().makeAsyncIterator()
            let settings = Container.mainPainKindPreference()
            let expected = PainKind.backPain

            settings.setKind(.backPain)

            let actual = await updates.next()
            #expect(actual == expected)
        }
    }

    @Test func aPickMadeBeforeTheUpdatesWereAskedForDoesNotArrive() async throws {
        let suiteName = "MainPainKindPreferenceTests.earlier.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        await withTestContainer {
            Container.mainPainKindDefaults.register { defaults }
            Container.mainPainKindPreference.useProduction()
            let sut = Container.mainPainKindPreference()
            sut.setKind(.headache)
            var updates = sut.kindUpdates().makeAsyncIterator()
            let expected = PainKind.backPain

            sut.setKind(.backPain)

            let actual = await updates.next()
            #expect(actual == expected)
        }
    }

    @Test func theSameKindPickedAgainArrivesAgain() async throws {
        let suiteName = "MainPainKindPreferenceTests.again.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        await withTestContainer {
            Container.mainPainKindDefaults.register { defaults }
            Container.mainPainKindPreference.useProduction()
            let sut = Container.mainPainKindPreference()
            var updates = sut.kindUpdates().makeAsyncIterator()
            let expected: [PainKind?] = [.headache, .headache]

            sut.setKind(.headache)
            sut.setKind(.headache)

            let first = await updates.next()
            let second = await updates.next()
            let actual = [first, second]
            #expect(actual == expected)
        }
    }

    @Test func theAppsPreferenceIsKeptInItsStandardDefaults() {
        withTestContainer {
            Container.mainPainKindDefaults.useProduction()
            let expected = UserDefaults.standard

            let actual = Container.mainPainKindDefaults()

            #expect(actual === expected)
        }
    }
}
