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
    @Test func aPersonOnTheirFirstLaunchHasNotFinished() throws {
        let suiteName = "OnboardingRecordTests.firstLaunch.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        withTestContainer {
            Container.onboardingDefaults.register { defaults }
            Container.onboardingRecord.useProduction()
            let sut = Container.onboardingRecord()

            let actual = sut.isFinished

            #expect(actual == false)
        }
    }

    @Test func markingItFinishedIsRead() throws {
        let suiteName = "OnboardingRecordTests.marked.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        withTestContainer {
            Container.onboardingDefaults.register { defaults }
            Container.onboardingRecord.useProduction()
            let sut = Container.onboardingRecord()

            sut.markFinished()

            let actual = sut.isFinished
            #expect(actual == true)
        }
    }

    @Test func markingItTwiceLeavesItFinished() throws {
        let suiteName = "OnboardingRecordTests.twice.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        withTestContainer {
            Container.onboardingDefaults.register { defaults }
            Container.onboardingRecord.useProduction()
            let sut = Container.onboardingRecord()

            sut.markFinished()
            sut.markFinished()

            let actual = sut.isFinished
            #expect(actual == true)
        }
    }

    // The fresh record reads through defaults opened afresh on the same suite, as the next launch
    // opens them.
    @Test func aRecordOnTheNextLaunchReadsTheMark() throws {
        let suiteName = "OnboardingRecordTests.nextLaunch.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let reopened = try #require(UserDefaults(suiteName: suiteName))
        withTestContainer {
            Container.onboardingDefaults.register { defaults }
            Container.onboardingRecord.useProduction()
            Container.onboardingRecord().markFinished()
            Container.onboardingDefaults.register { reopened }
            let sut = Container.onboardingRecord()

            let actual = sut.isFinished

            #expect(actual == true)
        }
    }

    // The key is what earlier launches wrote under; renaming it would show everyone the onboarding
    // again.
    @Test func aMarkKeptUnderOnboardingFinishedIsRead() throws {
        let suiteName = "OnboardingRecordTests.key.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(true, forKey: "onboardingFinished")
        withTestContainer {
            Container.onboardingDefaults.register { defaults }
            Container.onboardingRecord.useProduction()
            let sut = Container.onboardingRecord()

            let actual = sut.isFinished

            #expect(actual == true)
        }
    }

    @Test func aMarkIsKeptUnderOnboardingFinished() throws {
        let suiteName = "OnboardingRecordTests.keyWritten.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        withTestContainer {
            Container.onboardingDefaults.register { defaults }
            Container.onboardingRecord.useProduction()
            let sut = Container.onboardingRecord()

            sut.markFinished()

            let actual = defaults.bool(forKey: "onboardingFinished")
            #expect(actual == true)
        }
    }

    @Test func aKeptFalseCountsAsNotFinished() throws {
        let suiteName = "OnboardingRecordTests.false.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(false, forKey: "onboardingFinished")
        withTestContainer {
            Container.onboardingDefaults.register { defaults }
            Container.onboardingRecord.useProduction()
            let sut = Container.onboardingRecord()

            let actual = sut.isFinished

            #expect(actual == false)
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
