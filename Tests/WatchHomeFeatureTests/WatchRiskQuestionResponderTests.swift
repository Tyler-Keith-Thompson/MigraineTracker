import Afluent
import DependencyInjection
import Foundation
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

    #if os(watchOS)
        // The watch app's notification center, which only a hosted test has: the iPhone's category,
        // with its Yes and No, and this responder as the delegate.
        @Test func registeringGivesTheWatchTheQuestionsCategoryAndItsDelegate() async {
            await withTestContainer {
                Container.riskQuestionAnswerSender.register { MockRiskQuestionAnswerSender() }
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
