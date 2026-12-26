import Afluent
import Clocks
import DependencyInjection
import Foundation
import LocalNotificationsModule
import MigraineLog
import Mockable
import RiskQuestionModule
import Testing
import UserNotifications
import WatchTransfer
import WatchHomeFeature

// The watch's notification delegate with its answer sender real, over a mocked migraine sender and
// watch session, and the wall clock fixed: what a Yes or No tapped on the wrist sets going. Hosted in
// the watch simulator (HOSTED_SIMULATOR_TESTS), where the app's notification center exists.
// 2026-12-15T15:00Z is 1_797_346_800.
@Suite(.serialized, .timeLimit(.minutes(1)))
struct WatchRiskQuestionResponderTests {
    @Test func aYesOnTheWatchIsKeptThroughTheMigraineSenderNamedByTheQuestion() async throws {
        try await withTestContainer {
            Container.riskQuestionAnswerSender.useProduction()
            Container.localNotifications.register { MockLocalNotifications() }
            let askedAt = Date(timeIntervalSince1970: 1_797_346_800)
            let question = RiskQuestion(kind: PainKind.migraine.category, moment: .now(askedAt: askedAt))
            let migraines = MockMigraineSender()
            given(migraines).keep(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.migraineSender.register { migraines }
            let session = MockWatchSession()
            Container.watchSession.register { session }
            let clock = MockWallClock()
            given(clock).now.willReturn(askedAt.addingTimeInterval(120))
            Container.migraineLogClock.register { clock }
            let userInfo: [AnyHashable: Any] = try question.userInfo()
            let expected = MigraineEntry(id: question.entryIdentifier, start: askedAt, kind: .migraine)

            let sut = WatchRiskQuestionResponder()
            await sut.answer(actionIdentifier: RiskQuestionCategory.yesIdentifier, userInfo: userInfo)

            verify(migraines).keep(.value(expected)).called(.once)
            verify(session).transferUserInfo(.any).called(.never)
        }
    }

    @Test func aNoOnTheWatchIsSentToTheIPhone() async throws {
        try await withTestContainer {
            Container.riskQuestionAnswerSender.useProduction()
            Container.localNotifications.register { MockLocalNotifications() }
            let answeredAt = Date(timeIntervalSince1970: 1_797_346_860)
            let question = RiskQuestion(kind: PainKind.headache.category, moment: .now(askedAt: Date(timeIntervalSince1970: 1_797_346_800)))
            let migraines = MockMigraineSender()
            Container.migraineSender.register { migraines }
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let clock = MockWallClock()
            given(clock).now.willReturn(answeredAt)
            Container.migraineLogClock.register { clock }
            let userInfo: [AnyHashable: Any] = try question.userInfo()
            let expected = try RiskQuestionAnswer(question: question, answer: .no, answeredAt: answeredAt).userInfo()

            let sut = WatchRiskQuestionResponder()
            await sut.answer(actionIdentifier: RiskQuestionCategory.noIdentifier, userInfo: userInfo)

            verify(session).transferUserInfo(.value(expected)).called(.once)
            verify(migraines).keep(.any).called(.never)
        }
    }

    // Tapping the notification itself, dismissing it, or an action of another category answers
    // nothing, so nothing is kept or sent.
    @Test(arguments: [
        "com.apple.UNNotificationDefaultActionIdentifier",
        "com.apple.UNNotificationDismissActionIdentifier",
        "somethingElse.yes"
    ])
    func anyOtherActionSendsNothing(action: String) async throws {
        try await withTestContainer {
            Container.riskQuestionAnswerSender.useProduction()
            Container.localNotifications.register { MockLocalNotifications() }
            let question = RiskQuestion(kind: PainKind.migraine.category, moment: .now(askedAt: Date(timeIntervalSince1970: 1_797_346_800)))
            let migraines = MockMigraineSender()
            Container.migraineSender.register { migraines }
            let session = MockWatchSession()
            Container.watchSession.register { session }
            let clock = MockWallClock()
            given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_346_860))
            Container.migraineLogClock.register { clock }
            let userInfo: [AnyHashable: Any] = try question.userInfo()

            let sut = WatchRiskQuestionResponder()
            await sut.answer(actionIdentifier: action, userInfo: userInfo)

            verify(migraines).keep(.any).called(.never)
            verify(session).transferUserInfo(.any).called(.never)
        }
    }

    @Test func aYesToANotificationThatAskedNothingSendsNothing() async {
        await withTestContainer {
            Container.riskQuestionAnswerSender.useProduction()
            Container.localNotifications.register { MockLocalNotifications() }
            let migraines = MockMigraineSender()
            Container.migraineSender.register { migraines }
            let session = MockWatchSession()
            Container.watchSession.register { session }
            let clock = MockWallClock()
            given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_346_860))
            Container.migraineLogClock.register { clock }
            let userInfo: [AnyHashable: Any] = ["riskQuestion": "not json"]

            let sut = WatchRiskQuestionResponder()
            await sut.answer(actionIdentifier: RiskQuestionCategory.yesIdentifier, userInfo: userInfo)

            verify(migraines).keep(.any).called(.never)
            verify(session).transferUserInfo(.any).called(.never)
        }
    }

    // The answer is lost, logged; the delegate still returns, so the system can suspend the app.
    @Test func aNoWhileTheSessionIsntActivatedIsTriedOnceAndTheDelegateReturns() async throws {
        try await withTestContainer {
            Container.riskQuestionAnswerSender.useProduction()
            Container.localNotifications.register { MockLocalNotifications() }
            let question = RiskQuestion(kind: PainKind.migraine.category, moment: .overnight(hour: Date(timeIntervalSince1970: 1_797_346_800)))
            Container.migraineSender.register { MockMigraineSender() }
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask { throw WatchSessionError.notActivated }.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let clock = MockWallClock()
            given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_375_600))
            Container.migraineLogClock.register { clock }
            let userInfo: [AnyHashable: Any] = try question.userInfo()

            let sut = WatchRiskQuestionResponder()
            await sut.answer(actionIdentifier: RiskQuestionCategory.noIdentifier, userInfo: userInfo)

            verify(session).transferUserInfo(.any).called(.once)
        }
    }

    // The watch's own log is what failed, so the words send the person to the iPhone.
    @Test func aYesTheWatchsLogCannotKeepIsToldOfBeforeTheDelegateReturns() async throws {
        try await withTestContainer {
            Container.riskQuestionAnswerSender.useProduction()
            Container.migraineSender.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .allowed }.eraseToAnyUnitOfWork() }
            given(notifications).post(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }
            let log = MockMigraineLogStore()
            given(log).entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
            given(log).append(.any).willProduce { _ in DeferredTask { throw MigraineLogError.missingDataKey }.eraseToAnyUnitOfWork() }
            Container.migraineLogStore.register { log }
            let session = MockWatchSession()
            Container.watchSession.register { session }
            let askedAt = Date(timeIntervalSince1970: 1_797_346_800)
            let clock = MockWallClock()
            given(clock).now.willReturn(askedAt)
            Container.migraineLogClock.register { clock }
            let userInfo: [AnyHashable: Any] = try RiskQuestion(kind: PainKind.headache.category, moment: .now(askedAt: askedAt)).userInfo()
            let expected = LocalNotification(
                identifier: "unsavedYes:highHeadacheRisk",
                title: "Your headache wasn't saved",
                body: "Open Headfront on your iPhone to log it."
            )

            let sut = WatchRiskQuestionResponder()
            await sut.answer(actionIdentifier: RiskQuestionCategory.yesIdentifier, userInfo: userInfo)

            verify(notifications).post(.value(expected)).called(.once)
            verify(notifications).requestProvisionalPermission().called(.never)
            verify(session).transferUserInfo(.any).called(.never)
        }
    }

    // What the provisional request leaves the permission as decides whether anything is posted.
    @Test(arguments: [(NotificationPermission.allowed, 1), (.undecided, 0), (.denied, 0)])
    func anUndecidedPermissionIsTakenProvisionallyFirst(given permission: NotificationPermission, posted: Int) async throws {
        try await withTestContainer {
            Container.riskQuestionAnswerSender.useProduction()
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .undecided }.eraseToAnyUnitOfWork() }
            given(notifications).requestProvisionalPermission().willProduce { DeferredTask { permission }.eraseToAnyUnitOfWork() }
            given(notifications).post(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }
            let migraines = MockMigraineSender()
            given(migraines).keep(.any).willProduce { _ in DeferredTask { throw MigraineLogError.cannotSave }.eraseToAnyUnitOfWork() }
            Container.migraineSender.register { migraines }
            Container.watchSession.register { MockWatchSession() }
            let hour = Date(timeIntervalSince1970: 1_797_346_800)
            let clock = MockWallClock()
            given(clock).now.willReturn(hour.addingTimeInterval(6 * 3_600))
            Container.migraineLogClock.register { clock }
            let userInfo: [AnyHashable: Any] = try RiskQuestion(kind: PainKind.migraine.category, moment: .overnight(hour: hour)).userInfo()
            let expected = LocalNotification(
                identifier: "unsavedYes:highMigraineRisk",
                title: "Your migraine wasn't saved",
                body: "Open Headfront on your iPhone and add it in History."
            )

            let sut = WatchRiskQuestionResponder()
            await sut.answer(actionIdentifier: RiskQuestionCategory.yesIdentifier, userInfo: userInfo)

            verify(notifications).requestProvisionalPermission().called(.once)
            verify(notifications).requestPermission().called(.never)
            verify(notifications).post(.value(expected)).called(.exactly(posted))
        }
    }

    @Test func aFailedYesPostsNothingWhenNotificationsAreDenied() async throws {
        try await withTestContainer {
            Container.riskQuestionAnswerSender.useProduction()
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .denied }.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }
            let migraines = MockMigraineSender()
            given(migraines).keep(.any).willProduce { _ in DeferredTask { throw MigraineLogError.cannotSave }.eraseToAnyUnitOfWork() }
            Container.migraineSender.register { migraines }
            Container.watchSession.register { MockWatchSession() }
            let askedAt = Date(timeIntervalSince1970: 1_797_346_800)
            let clock = MockWallClock()
            given(clock).now.willReturn(askedAt)
            Container.migraineLogClock.register { clock }
            let userInfo: [AnyHashable: Any] = try RiskQuestion(kind: PainKind.migraine.category, moment: .now(askedAt: askedAt)).userInfo()

            let sut = WatchRiskQuestionResponder()
            await sut.answer(actionIdentifier: RiskQuestionCategory.yesIdentifier, userInfo: userInfo)

            verify(notifications).permission().called(.once)
            verify(notifications).requestProvisionalPermission().called(.never)
            verify(notifications).post(.any).called(.never)
        }
    }

    // A system that refuses the notification leaves nothing more to do than log it.
    @Test func aNotificationTheSystemRefusesIsTriedOnceAndTheDelegateReturns() async throws {
        try await withTestContainer {
            Container.riskQuestionAnswerSender.useProduction()
            let notifications = MockLocalNotifications()
            given(notifications).permission().willProduce { DeferredTask { .allowed }.eraseToAnyUnitOfWork() }
            given(notifications).post(.any).willProduce { _ in DeferredTask { throw LocalNotificationsError.cannotPost }.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }
            let migraines = MockMigraineSender()
            given(migraines).keep(.any).willProduce { _ in DeferredTask { throw MigraineLogError.cannotSave }.eraseToAnyUnitOfWork() }
            Container.migraineSender.register { migraines }
            Container.watchSession.register { MockWatchSession() }
            let askedAt = Date(timeIntervalSince1970: 1_797_346_800)
            let clock = MockWallClock()
            given(clock).now.willReturn(askedAt)
            Container.migraineLogClock.register { clock }
            let userInfo: [AnyHashable: Any] = try RiskQuestion(kind: PainKind.migraine.category, moment: .now(askedAt: askedAt)).userInfo()

            let sut = WatchRiskQuestionResponder()
            await sut.answer(actionIdentifier: RiskQuestionCategory.yesIdentifier, userInfo: userInfo)

            verify(notifications).post(.any).called(.once)
        }
    }

    // Kept in the watch's log, it goes again at the next launch, so the person has nothing to do.
    @Test func aYesKeptWhoseTransferFailsPostsNothing() async throws {
        try await withTestContainer {
            Container.riskQuestionAnswerSender.useProduction()
            Container.migraineSender.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.migraineLogStore.useProduction()
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            let notifications = MockLocalNotifications()
            Container.localNotifications.register { notifications }
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask { throw WatchSessionError.notActivated }.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let askedAt = Date(timeIntervalSince1970: 1_797_346_800)
            let clock = MockWallClock()
            given(clock).now.willReturn(askedAt)
            Container.migraineLogClock.register { clock }
            let question = RiskQuestion(kind: PainKind.migraine.category, moment: .now(askedAt: askedAt))
            let userInfo: [AnyHashable: Any] = try question.userInfo()
            let expected = [question.entryIdentifier]

            let sut = WatchRiskQuestionResponder()
            await sut.answer(actionIdentifier: RiskQuestionCategory.yesIdentifier, userInfo: userInfo)
            let entries = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

            #expect(entries.map(\.id) == expected)
            verify(session).transferUserInfo(.any).called(.once)
            verify(notifications).permission().called(.never)
            verify(notifications).post(.any).called(.never)
        }
    }

    @Test func aCancelledYesPostsNothing() async throws {
        try await withTestContainer {
            Container.riskQuestionAnswerSender.useProduction()
            let notifications = MockLocalNotifications()
            Container.localNotifications.register { notifications }
            let migraines = MockMigraineSender()
            given(migraines).keep(.any).willProduce { _ in DeferredTask { throw CancellationError() }.eraseToAnyUnitOfWork() }
            Container.migraineSender.register { migraines }
            Container.watchSession.register { MockWatchSession() }
            let askedAt = Date(timeIntervalSince1970: 1_797_346_800)
            let clock = MockWallClock()
            given(clock).now.willReturn(askedAt)
            Container.migraineLogClock.register { clock }
            let userInfo: [AnyHashable: Any] = try RiskQuestion(kind: PainKind.migraine.category, moment: .now(askedAt: askedAt)).userInfo()

            let sut = WatchRiskQuestionResponder()
            await sut.answer(actionIdentifier: RiskQuestionCategory.yesIdentifier, userInfo: userInfo)

            verify(migraines).keep(.any).called(.once)
            verify(notifications).permission().called(.never)
            verify(notifications).post(.any).called(.never)
        }
    }

    // The person has nothing to log again, whatever a No failed with.
    @Test(arguments: [MigraineLogError.cannotSave as any Error, WatchSessionError.notActivated])
    func aFailedNoPostsNothing(error: any Error) async throws {
        try await withTestContainer {
            let sender = MockRiskQuestionAnswerSender()
            given(sender).send(.any).willProduce { _ in DeferredTask { throw error }.eraseToAnyUnitOfWork() }
            Container.riskQuestionAnswerSender.register { sender }
            let notifications = MockLocalNotifications()
            Container.localNotifications.register { notifications }
            let askedAt = Date(timeIntervalSince1970: 1_797_346_800)
            let clock = MockWallClock()
            given(clock).now.willReturn(askedAt)
            Container.migraineLogClock.register { clock }
            let userInfo: [AnyHashable: Any] = try RiskQuestion(kind: PainKind.migraine.category, moment: .now(askedAt: askedAt)).userInfo()

            let sut = WatchRiskQuestionResponder()
            await sut.answer(actionIdentifier: RiskQuestionCategory.noIdentifier, userInfo: userInfo)

            verify(sender).send(.any).called(.once)
            verify(notifications).permission().called(.never)
            verify(notifications).post(.any).called(.never)
        }
    }

    #if os(watchOS)
        // The watch app's notification center, which only a hosted test has: the iPhone's category,
        // with its Yes and No, and this responder as the delegate.
        @Test func registeringGivesTheWatchTheQuestionsCategoryAndItsDelegate() async {
            await withTestContainer {
                Container.riskQuestionAnswerSender.register { MockRiskQuestionAnswerSender() }
                Container.localNotifications.register { MockLocalNotifications() }
                Container.migraineLogClock.register { MockWallClock() }
                let center = UNUserNotificationCenter.current()
                let expected = ["riskQuestion.yes", "riskQuestion.no"]

                let sut = WatchRiskQuestionResponder()
                sut.register(on: center)
                let categories = await center.notificationCategories()
                let actual = categories.first { $0.identifier == RiskQuestionCategory.identifier }?.actions.map(\.identifier)

                #expect(actual == expected)
                #expect(center.delegate === sut)
            }
        }
    #endif
}
