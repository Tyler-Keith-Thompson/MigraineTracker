import Afluent
import DependencyInjection
import Foundation
import Mockable
import Testing
@testable import MigraineRiskService

// The real preference over a defaults suite of the test's own (named after it and unique to the run)
// and mocked notifications.
@Suite(.timeLimit(.minutes(1)))
struct MatchNotificationPreferenceTests {
    @Test func theNotificationIsOffUntilThePersonTurnsItOn() throws {
        let suiteName = "MatchNotificationPreferenceTests.off.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        withTestContainer {
            let notifications = MockLocalNotifications()
            Container.migraineRiskNotifications.register { notifications }
            Container.matchNotificationDefaults.register { defaults }
            Container.matchNotificationPreference.useProduction()

            let actual = Container.matchNotificationPreference().isOn

            #expect(!actual)
            verify(notifications).requestPermission().called(.never)
        }
    }

    @Test(arguments: [NotificationPermission.allowed, .denied, .undecided])
    func turningItOnKeepsItOnAndYieldsThePersonsAnswer(permission: NotificationPermission) async throws {
        let suiteName = "MatchNotificationPreferenceTests.on.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        try await withTestContainer {
            let notifications = MockLocalNotifications()
            given(notifications).requestPermission().willProduce { DeferredTask { permission }.eraseToAnyUnitOfWork() }
            Container.migraineRiskNotifications.register { notifications }
            Container.matchNotificationDefaults.register { defaults }
            Container.matchNotificationPreference.useProduction()
            let sut = Container.matchNotificationPreference()

            let actual = try await sut.turnOn().execute()

            #expect(actual == permission)
            #expect(sut.isOn)
            #expect(defaults.bool(forKey: "forecastMatchNotification"))
            verify(notifications).requestPermission().called(.once)
        }
    }

    // Kept before the system asks, so a person who leaves the question unanswered still has it on.
    @Test func thePickIsKeptBeforeTheSystemAsks() async throws {
        let suiteName = "MatchNotificationPreferenceTests.beforeAsking.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        await withTestContainer {
            let notifications = MockLocalNotifications()
            given(notifications).requestPermission().willProduce {
                DeferredTask<NotificationPermission> { throw CancellationError() }.eraseToAnyUnitOfWork()
            }
            Container.migraineRiskNotifications.register { notifications }
            Container.matchNotificationDefaults.register { defaults }
            Container.matchNotificationPreference.useProduction()
            let sut = Container.matchNotificationPreference()

            let result = try? await sut.turnOn().execute()

            #expect(result == nil)
            #expect(sut.isOn)
        }
    }

    // The pick is kept when the work is made, and only the question waits for it to run.
    @Test func thePickIsKeptAtOnceAndOnlyTheQuestionWaitsForTheWork() throws {
        let suiteName = "MatchNotificationPreferenceTests.lazy.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        withTestContainer {
            let notifications = MockLocalNotifications()
            Container.migraineRiskNotifications.register { notifications }
            Container.matchNotificationDefaults.register { defaults }
            Container.matchNotificationPreference.useProduction()
            let sut = Container.matchNotificationPreference()

            _ = sut.turnOn()

            #expect(sut.isOn)
            verify(notifications).requestPermission().called(.never)
        }
    }

    // Settings' task is cancelled when the person leaves the screen, which can be before the work
    // starts: the work then never runs, but the pick stands.
    @Test func workCancelledBeforeItRunsStillKeepsThePick() async throws {
        let suiteName = "MatchNotificationPreferenceTests.cancelled.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        await withTestContainer {
            let notifications = MockLocalNotifications()
            Container.migraineRiskNotifications.register { notifications }
            Container.matchNotificationDefaults.register { defaults }
            Container.matchNotificationPreference.useProduction()
            let sut = Container.matchNotificationPreference()
            let work = sut.turnOn()
            work.cancel()

            let result = try? await work.execute()

            #expect(result == nil)
            #expect(sut.isOn)
            verify(notifications).requestPermission().called(.never)
        }
    }

    @Test func turningItOffKeepsItOff() throws {
        let suiteName = "MatchNotificationPreferenceTests.offAgain.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(true, forKey: "forecastMatchNotification")
        withTestContainer {
            let notifications = MockLocalNotifications()
            Container.migraineRiskNotifications.register { notifications }
            Container.matchNotificationDefaults.register { defaults }
            Container.matchNotificationPreference.useProduction()
            let sut = Container.matchNotificationPreference()
            let before = sut.isOn

            sut.turnOff()

            #expect(before)
            #expect(!sut.isOn)
            #expect(!defaults.bool(forKey: "forecastMatchNotification"))
        }
    }
}
