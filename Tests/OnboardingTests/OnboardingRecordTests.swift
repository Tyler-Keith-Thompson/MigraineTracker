import DependencyInjection
import Foundation
import Testing
@testable import Onboarding

// Each test keeps its record in a defaults suite of its own, named after it and made unique to the
// run, registered on the record's defaults seam, and removed when the test ends: defaults are shared
// by every process on the Mac, so a fixed name would let a parallel run of the same tests (two
// checkouts, or `just mutate`) mark or clear this one's record.
@Suite(.timeLimit(.minutes(1)))
struct OnboardingRecordTests {
    @Test func aPersonOnTheirFirstLaunchHasSeenNoPage() throws {
        let suiteName = "OnboardingRecordTests.firstLaunch.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        withTestContainer {
            Container.onboardingDefaults.register { defaults }
            Container.onboardingRecord.useProduction()
            let sut = Container.onboardingRecord()
            let expected: Set<OnboardingPage> = []

            let actual = sut.seenPages

            #expect(actual == expected)
        }
    }

    @Test func aPersonOnTheirFirstLaunchHasEveryPageUnseenInOrder() throws {
        let suiteName = "OnboardingRecordTests.firstLaunchUnseen.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        withTestContainer {
            Container.onboardingDefaults.register { defaults }
            Container.onboardingRecord.useProduction()
            let sut = Container.onboardingRecord()
            let expected: [OnboardingPage] = [
                .weather, .pressure, .headfront, .motion, .location, .sharing,
                .notifications, .health, .medications, .calendar, .sync, .mainKind
            ]

            let actual = sut.unseenPages

            #expect(actual == expected)
        }
    }

    @Test func pagesMarkedSeenAreRead() throws {
        let suiteName = "OnboardingRecordTests.marked.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        withTestContainer {
            Container.onboardingDefaults.register { defaults }
            Container.onboardingRecord.useProduction()
            let sut = Container.onboardingRecord()
            let expected: Set<OnboardingPage> = [.weather, .health]

            sut.markSeen([.weather, .health])

            let actual = sut.seenPages
            #expect(actual == expected)
        }
    }

    @Test func pagesMarkedLaterJoinThoseMarkedBefore() throws {
        let suiteName = "OnboardingRecordTests.twice.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        withTestContainer {
            Container.onboardingDefaults.register { defaults }
            Container.onboardingRecord.useProduction()
            let sut = Container.onboardingRecord()
            let expected: Set<OnboardingPage> = [.weather, .sync, .mainKind]

            sut.markSeen([.weather, .sync])
            sut.markSeen([.sync, .mainKind])

            let actual = sut.seenPages
            #expect(actual == expected)
        }
    }

    @Test func markingNoPageLeavesTheRecordAsItWas() throws {
        let suiteName = "OnboardingRecordTests.none.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        withTestContainer {
            Container.onboardingDefaults.register { defaults }
            Container.onboardingRecord.useProduction()
            let sut = Container.onboardingRecord()
            let expected: Set<OnboardingPage> = [.calendar]

            sut.markSeen([.calendar])
            sut.markSeen([])

            let actual = sut.seenPages
            #expect(actual == expected)
        }
    }

    @Test func somePagesSeenLeaveOnlyTheRestUnseenInOrder() throws {
        let suiteName = "OnboardingRecordTests.someSeen.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        withTestContainer {
            Container.onboardingDefaults.register { defaults }
            Container.onboardingRecord.useProduction()
            let sut = Container.onboardingRecord()
            let expected: [OnboardingPage] = [.notifications, .health, .medications, .calendar, .sync, .mainKind]

            sut.markSeen(OnboardingPage.firstOnboarding)

            let actual = sut.unseenPages
            #expect(actual == expected)
        }
    }

    @Test func everyPageSeenLeavesNoneUnseen() throws {
        let suiteName = "OnboardingRecordTests.allSeen.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        withTestContainer {
            Container.onboardingDefaults.register { defaults }
            Container.onboardingRecord.useProduction()
            let sut = Container.onboardingRecord()
            let expected: [OnboardingPage] = []

            sut.markSeen(Set(OnboardingPage.allCases))

            let actual = sut.unseenPages
            #expect(actual == expected)
        }
    }

    // The fresh record reads through defaults opened afresh on the same suite, as the next launch
    // opens them.
    @Test func aRecordOnTheNextLaunchReadsThePagesSeen() throws {
        let suiteName = "OnboardingRecordTests.nextLaunch.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let reopened = try #require(UserDefaults(suiteName: suiteName))
        withTestContainer {
            Container.onboardingDefaults.register { defaults }
            Container.onboardingRecord.useProduction()
            Container.onboardingRecord().markSeen([.motion, .notifications])
            Container.onboardingDefaults.register { reopened }
            let sut = Container.onboardingRecord()
            let expected: Set<OnboardingPage> = [.motion, .notifications]

            let actual = sut.seenPages

            #expect(actual == expected)
        }
    }

    // The identifiers are what later launches and versions read; changing one would show that page
    // again to everyone who has seen it.
    @Test func pagesAreKeptUnderOnboardingPagesSeenByTheirStableIdentifiersSorted() throws {
        let suiteName = "OnboardingRecordTests.keyWritten.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        withTestContainer {
            Container.onboardingDefaults.register { defaults }
            Container.onboardingRecord.useProduction()
            let sut = Container.onboardingRecord()
            let expected = [
                "calendar", "headfront", "health", "location", "mainKind", "medications", "motion",
                "notifications", "pressure", "sharing", "sync", "weather"
            ]

            sut.markSeen(Set(OnboardingPage.allCases))

            let actual = defaults.stringArray(forKey: "onboardingPagesSeen")
            #expect(actual == expected)
        }
    }

    @Test func pagesKeptUnderOnboardingPagesSeenAreRead() throws {
        let suiteName = "OnboardingRecordTests.keyRead.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(["sharing", "mainKind"], forKey: "onboardingPagesSeen")
        withTestContainer {
            Container.onboardingDefaults.register { defaults }
            Container.onboardingRecord.useProduction()
            let sut = Container.onboardingRecord()
            let expected: Set<OnboardingPage> = [.sharing, .mainKind]

            let actual = sut.seenPages

            #expect(actual == expected)
        }
    }

    // A later version may name pages this one doesn't have: they read as nothing here, and stay kept
    // for that version to read once it is back.
    @Test func anIdentifierThisVersionDoesNotKnowIsPassedOverAndKept() throws {
        let suiteName = "OnboardingRecordTests.unknown.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(["fromLaterVersion", "weather"], forKey: "onboardingPagesSeen")
        withTestContainer {
            Container.onboardingDefaults.register { defaults }
            Container.onboardingRecord.useProduction()
            let sut = Container.onboardingRecord()
            let expectedSeen: Set<OnboardingPage> = [.weather, .sync]
            let expectedKept = ["fromLaterVersion", "sync", "weather"]

            sut.markSeen([.sync])

            let actualSeen = sut.seenPages
            let actualKept = defaults.stringArray(forKey: "onboardingPagesSeen")
            #expect(actualSeen == expectedSeen)
            #expect(actualKept == expectedKept)
        }
    }

    // Migration: earlier versions kept only whether the person finished or skipped (both as true).
    @Test func aPersonWhoFinishedOrSkippedTheFirstOnboardingHasSeenItsPages() throws {
        let suiteName = "OnboardingRecordTests.migrated.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(true, forKey: "onboardingFinished")
        withTestContainer {
            Container.onboardingDefaults.register { defaults }
            Container.onboardingRecord.useProduction()
            let sut = Container.onboardingRecord()
            let expected: Set<OnboardingPage> = [.weather, .pressure, .headfront, .motion, .location, .sharing]

            let actual = sut.seenPages

            #expect(actual == expected)
        }
    }

    @Test func aPersonWhoFinishedOrSkippedTheFirstOnboardingHasOnlyTheNewPagesUnseen() throws {
        let suiteName = "OnboardingRecordTests.migratedUnseen.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(true, forKey: "onboardingFinished")
        withTestContainer {
            Container.onboardingDefaults.register { defaults }
            Container.onboardingRecord.useProduction()
            let sut = Container.onboardingRecord()
            let expected: [OnboardingPage] = [.notifications, .health, .medications, .calendar, .sync, .mainKind]

            let actual = sut.unseenPages

            #expect(actual == expected)
        }
    }

    @Test func pagesMarkedAfterTheMigrationJoinTheFirstOnboardingsPages() throws {
        let suiteName = "OnboardingRecordTests.migratedMarked.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(true, forKey: "onboardingFinished")
        withTestContainer {
            Container.onboardingDefaults.register { defaults }
            Container.onboardingRecord.useProduction()
            let sut = Container.onboardingRecord()
            let expected: Set<OnboardingPage> = [.weather, .pressure, .headfront, .motion, .location, .sharing, .calendar]

            sut.markSeen([.calendar])

            let actual = sut.seenPages
            #expect(actual == expected)
        }
    }

    @Test func anOldMarkOfFalseCountsAsNoPageSeen() throws {
        let suiteName = "OnboardingRecordTests.false.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(false, forKey: "onboardingFinished")
        withTestContainer {
            Container.onboardingDefaults.register { defaults }
            Container.onboardingRecord.useProduction()
            let sut = Container.onboardingRecord()
            let expected: Set<OnboardingPage> = []

            let actual = sut.seenPages

            #expect(actual == expected)
        }
    }

    // Once pages are kept under the new key, it alone is read: the old mark says nothing more.
    @Test func pagesKeptUnderTheNewKeyAreReadOverTheOldMark() throws {
        let suiteName = "OnboardingRecordTests.newOverOld.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(true, forKey: "onboardingFinished")
        defaults.set(["weather"], forKey: "onboardingPagesSeen")
        withTestContainer {
            Container.onboardingDefaults.register { defaults }
            Container.onboardingRecord.useProduction()
            let sut = Container.onboardingRecord()
            let expected: Set<OnboardingPage> = [.weather]

            let actual = sut.seenPages

            #expect(actual == expected)
        }
    }

    @Test func theAppsRecordIsKeptInItsStandardDefaults() {
        withTestContainer {
            Container.onboardingDefaults.useProduction()
            let expected = UserDefaults.standard

            let actual = Container.onboardingDefaults()

            #expect(actual === expected)
        }
    }
}
