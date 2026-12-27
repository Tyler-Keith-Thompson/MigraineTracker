import Afluent
import DependencyInjection
import Foundation
import HealthService
import LocalNotificationsModule
import MigraineLog
import MigraineLogging
import Mockable
import RiskQuestionModule
import Testing
@testable import MigraineRiskService

// What a Yes the log can't keep tells the person, over a mocked log and mocked notifications.
// RiskQuestionAnswerHandlerTests pins it for a question about now. Times count from 2026-12-16
// 00:00 UTC.
@Suite(.timeLimit(.minutes(1)))
struct RiskQuestionAnswerUnsavedTests {
    @Test func aYesAboutTheNightTheLogCannotKeepSendsThePersonToHistory() async {
        await withTestContainer {
            Container.riskQuestionAnswerHandler.useProduction()
            Container.unkeptMigraines.useProduction()
            Container.pendingHealthRemovals.useProduction()
            Container.healthWriteQueue.useProduction()
            Container.migraineModelStore.useProduction()
            Container.healthService.register { MockHealthService() }
            let log = MockMigraineLogStore()
            given(log).entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
            given(log).append(.any).willProduce { _ in DeferredTask { throw MigraineLogError.cannotSave }.eraseToAnyUnitOfWork() }
            Container.migraineLogStore.register { log }
            let notifications = MockLocalNotifications()
            given(notifications).post(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }
            let two = Date(timeIntervalSince1970: 1_797_379_200 + 2 * 3_600)
            let answer = RiskQuestionAnswer(
                question: RiskQuestion(kind: PainKind.backPain.category, moment: .overnight(hour: two)),
                answer: .yes,
                answeredAt: two.addingTimeInterval(6 * 3_600)
            )
            let expected = LocalNotification(
                identifier: "unsavedYes:highBackPainRisk",
                title: "Your back pain wasn't saved",
                body: "Open Headfront and add it in History."
            )

            await #expect(throws: MigraineLogError.cannotSave) {
                try await Container.riskQuestionAnswerHandler().handle(answer).execute()
            }

            verify(notifications).post(.value(expected)).called(.once)
        }
    }

    @Test func aNotificationThatCannotBeShownLeavesTheYessOwnErrorThrown() async {
        await withTestContainer {
            Container.riskQuestionAnswerHandler.useProduction()
            Container.unkeptMigraines.useProduction()
            Container.pendingHealthRemovals.useProduction()
            Container.healthWriteQueue.useProduction()
            Container.migraineModelStore.useProduction()
            Container.healthService.register { MockHealthService() }
            let log = MockMigraineLogStore()
            given(log).entries(in: .any).willProduce { _ in DeferredTask { throw MigraineLogError.cannotFetch }.eraseToAnyUnitOfWork() }
            Container.migraineLogStore.register { log }
            let notifications = MockLocalNotifications()
            given(notifications).post(.any).willProduce { _ in DeferredTask { throw LocalNotificationsError.cannotPost }.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }
            let askedAt = Date(timeIntervalSince1970: 1_797_379_200 + 14 * 3_600)
            let answer = RiskQuestionAnswer(
                question: RiskQuestion(kind: PainKind.migraine.category, moment: .now(askedAt: askedAt)),
                answer: .yes,
                answeredAt: askedAt
            )

            await #expect(throws: MigraineLogError.cannotFetch) {
                try await Container.riskQuestionAnswerHandler().handle(answer).execute()
            }

            verify(notifications).post(.any).called(.once)
        }
    }

    @Test func aCancelledYesPostsNothing() async {
        await withTestContainer {
            Container.riskQuestionAnswerHandler.useProduction()
            Container.unkeptMigraines.useProduction()
            Container.pendingHealthRemovals.useProduction()
            Container.healthWriteQueue.useProduction()
            Container.migraineModelStore.useProduction()
            Container.healthService.register { MockHealthService() }
            let log = MockMigraineLogStore()
            given(log).entries(in: .any).willProduce { _ in DeferredTask { throw CancellationError() }.eraseToAnyUnitOfWork() }
            Container.migraineLogStore.register { log }
            let notifications = MockLocalNotifications()
            given(notifications).post(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }
            let askedAt = Date(timeIntervalSince1970: 1_797_379_200 + 14 * 3_600)
            let answer = RiskQuestionAnswer(
                question: RiskQuestion(kind: PainKind.migraine.category, moment: .now(askedAt: askedAt)),
                answer: .yes,
                answeredAt: askedAt
            )

            await #expect(throws: CancellationError.self) {
                try await Container.riskQuestionAnswerHandler().handle(answer).execute()
            }

            verify(notifications).post(.any).called(.never)
        }
    }
}
