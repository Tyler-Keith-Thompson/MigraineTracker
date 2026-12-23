import Afluent
import DependencyInjection
import Foundation
import MigraineLog
import Mockable
import RiskQuestionModule
import Testing
import WatchTransfer

// The watch's answer sender with the migraine sender and the watch session mocked.
// 2026-12-15T15:00Z is 1_797_346_800.
@Suite(.timeLimit(.minutes(1)))
struct RiskQuestionAnswerSenderTests {
    // Named by the question and starting when it was asked, as the iPhone's Yes to it would log it,
    // so the iPhone keeps one when the person answers on both.
    @Test func aYesKeepsTheQuestionsEntryThroughTheMigraineSender() async throws {
        try await withTestContainer {
            Container.riskQuestionAnswerSender.useProduction()
            let askedAt = Date(timeIntervalSince1970: 1_797_346_800)
            let question = RiskQuestion(kind: PainKind.headache.category, moment: .now(askedAt: askedAt))
            let migraines = MockMigraineSender()
            given(migraines).keep(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.migraineSender.register { migraines }
            let session = MockWatchSession()
            Container.watchSession.register { session }
            let expected = MigraineEntry(id: question.entryIdentifier, start: askedAt, kind: .headache)

            let sut = Container.riskQuestionAnswerSender()
            try await sut.send(RiskQuestionAnswer(question: question, answer: .yes, answeredAt: askedAt.addingTimeInterval(300))).execute()

            verify(migraines).keep(.value(expected)).called(.once)
            verify(session).transferUserInfo(.any).called(.never)
        }
    }

    @Test func aYesAboutTheNightStartsAtTheHourAskedAbout() async throws {
        try await withTestContainer {
            Container.riskQuestionAnswerSender.useProduction()
            let hour = Date(timeIntervalSince1970: 1_797_346_800 - 12 * 3_600)
            let question = RiskQuestion(kind: PainKind.migraine.category, moment: .overnight(hour: hour))
            let migraines = MockMigraineSender()
            given(migraines).keep(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.migraineSender.register { migraines }
            Container.watchSession.register { MockWatchSession() }
            let expected = MigraineEntry(id: question.entryIdentifier, start: hour, kind: .migraine)

            let sut = Container.riskQuestionAnswerSender()
            try await sut.send(RiskQuestionAnswer(question: question, answer: .yes, answeredAt: Date(timeIntervalSince1970: 1_797_346_800))).execute()

            verify(migraines).keep(.value(expected)).called(.once)
        }
    }

    @Test func aYesTheWatchsLogCouldntKeepThrowsItsError() async {
        await withTestContainer {
            Container.riskQuestionAnswerSender.useProduction()
            let question = RiskQuestion(kind: PainKind.migraine.category, moment: .now(askedAt: Date(timeIntervalSince1970: 1_797_346_800)))
            let migraines = MockMigraineSender()
            given(migraines).keep(.any).willProduce { _ in DeferredTask { throw MigraineLogError.cannotSave }.eraseToAnyUnitOfWork() }
            Container.migraineSender.register { migraines }
            Container.watchSession.register { MockWatchSession() }

            let answer = RiskQuestionAnswer(question: question, answer: .yes, answeredAt: Date(timeIntervalSince1970: 1_797_346_860))

            let sut = Container.riskQuestionAnswerSender()

            await #expect(throws: MigraineLogError.cannotSave) {
                try await sut.send(answer).execute()
            }
        }
    }

    @Test func aNoIsSentToTheIPhoneAsTheAnswer() async throws {
        try await withTestContainer {
            Container.riskQuestionAnswerSender.useProduction()
            let answer = RiskQuestionAnswer(
                question: RiskQuestion(kind: PainKind.backPain.category, moment: .now(askedAt: Date(timeIntervalSince1970: 1_797_346_800))),
                answer: .no,
                answeredAt: Date(timeIntervalSince1970: 1_797_346_860)
            )
            let migraines = MockMigraineSender()
            Container.migraineSender.register { migraines }
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let expected = try answer.userInfo()

            let sut = Container.riskQuestionAnswerSender()
            try await sut.send(answer).execute()

            verify(session).transferUserInfo(.value(expected)).called(.once)
            verify(migraines).keep(.any).called(.never)
        }
    }

    @Test func aNoWhileTheSessionIsntActivatedThrowsNotActivated() async {
        await withTestContainer {
            Container.riskQuestionAnswerSender.useProduction()
            let answer = RiskQuestionAnswer(
                question: RiskQuestion(kind: PainKind.migraine.category, moment: .now(askedAt: Date(timeIntervalSince1970: 1_797_346_800))),
                answer: .no,
                answeredAt: Date(timeIntervalSince1970: 1_797_346_860)
            )
            Container.migraineSender.register { MockMigraineSender() }
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask { throw WatchSessionError.notActivated }.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }

            let sut = Container.riskQuestionAnswerSender()

            await #expect(throws: WatchSessionError.notActivated) {
                try await sut.send(answer).execute()
            }
        }
    }
}
