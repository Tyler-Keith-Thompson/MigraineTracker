import Afluent
import DependencyInjection
import Foundation
import Mockable
import Testing
@testable import MigraineRiskService

// The real preference over a defaults suite of the test's own (named after it and unique to the run)
// and mocked notifications.
@Suite(.timeLimit(.minutes(1)))
struct HunchNotificationPreferenceTests {
    @Test func theNotificationIsOffUntilThePersonTurnsItOn() throws {
        let suiteName = "HunchNotificationPreferenceTests.off.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        withTestContainer {
            let notifications = MockLocalNotifications()
            Container.migraineRiskNotifications.register { notifications }
            Container.hunchNotificationDefaults.register { defaults }
            Container.hunchNotificationPreference.useProduction()

            let actual = Container.hunchNotificationPreference().isOn

            #expect(!actual)
            verify(notifications).requestPermission().called(.never)
        }
    }

    @Test(arguments: [NotificationPermission.allowed, .denied, .undecided])
    func turningItOnKeepsItOnAndYieldsThePersonsAnswer(permission: NotificationPermission) async throws {
        let suiteName = "HunchNotificationPreferenceTests.on.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        try await withTestContainer {
            let notifications = MockLocalNotifications()
            given(notifications).requestPermission().willProduce { DeferredTask { permission }.eraseToAnyUnitOfWork() }
            Container.migraineRiskNotifications.register { notifications }
            Container.hunchNotificationDefaults.register { defaults }
            Container.hunchNotificationPreference.useProduction()
            let sut = Container.hunchNotificationPreference()

            let actual = try await sut.turnOn().execute()

            #expect(actual == permission)
            #expect(sut.isOn)
            #expect(defaults.bool(forKey: "hunchNotification"))
            verify(notifications).requestPermission().called(.once)
        }
    }

    // Kept before the system asks, so a person who leaves the question unanswered still has it on.
    @Test func thePickIsKeptBeforeTheSystemAsks() async throws {
        let suiteName = "HunchNotificationPreferenceTests.beforeAsking.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        await withTestContainer {
            let notifications = MockLocalNotifications()
            given(notifications).requestPermission().willProduce {
                DeferredTask<NotificationPermission> { throw CancellationError() }.eraseToAnyUnitOfWork()
            }
            Container.migraineRiskNotifications.register { notifications }
            Container.hunchNotificationDefaults.register { defaults }
            Container.hunchNotificationPreference.useProduction()
            let sut = Container.hunchNotificationPreference()

            let result = try? await sut.turnOn().execute()

            #expect(result == nil)
            #expect(sut.isOn)
        }
    }

    // The pick is kept when the work is made, and only the question waits for it to run.
    @Test func thePickIsKeptAtOnceAndOnlyTheQuestionWaitsForTheWork() throws {
        let suiteName = "HunchNotificationPreferenceTests.lazy.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        withTestContainer {
            let notifications = MockLocalNotifications()
            Container.migraineRiskNotifications.register { notifications }
            Container.hunchNotificationDefaults.register { defaults }
            Container.hunchNotificationPreference.useProduction()
            let sut = Container.hunchNotificationPreference()

            _ = sut.turnOn()

            #expect(sut.isOn)
            verify(notifications).requestPermission().called(.never)
        }
    }

    // Settings' task is cancelled when the person leaves the screen, which can be before the work
    // starts: the work then never runs, but the pick stands.
    @Test func workCancelledBeforeItRunsStillKeepsThePick() async throws {
        let suiteName = "HunchNotificationPreferenceTests.cancelled.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        await withTestContainer {
            let notifications = MockLocalNotifications()
            Container.migraineRiskNotifications.register { notifications }
            Container.hunchNotificationDefaults.register { defaults }
            Container.hunchNotificationPreference.useProduction()
            let sut = Container.hunchNotificationPreference()
            let work = sut.turnOn()
            work.cancel()

            let result = try? await work.execute()

            #expect(result == nil)
            #expect(sut.isOn)
            verify(notifications).requestPermission().called(.never)
        }
    }

    @Test func turningItOffKeepsItOff() throws {
        let suiteName = "HunchNotificationPreferenceTests.offAgain.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(true, forKey: "hunchNotification")
        withTestContainer {
            let notifications = MockLocalNotifications()
            Container.migraineRiskNotifications.register { notifications }
            Container.hunchNotificationDefaults.register { defaults }
            Container.hunchNotificationPreference.useProduction()
            let sut = Container.hunchNotificationPreference()
            let before = sut.isOn

            sut.turnOff()

            #expect(before)
            #expect(!sut.isOn)
            #expect(!defaults.bool(forKey: "hunchNotification"))
        }
    }
}
