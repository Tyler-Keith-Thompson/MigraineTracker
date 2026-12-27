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

// The handler against the real migraine log, model store and Health write queue, in memory, with
// Health mocked. A Yes's copy to Health is a job on the queue nothing waits for, so each test queues
// one after it and waits on that. Times count from 2026-12-16 00:00 UTC.
@Suite(.timeLimit(.minutes(1)))
struct RiskQuestionAnswerHandlerTests {
    @Test func aYesWithinAnHourLogsTheKindAtTheQuestionsTimeAndCopiesItToHealth() async throws {
        try await withTestContainer {
            Container.riskQuestionAnswerHandler.useProduction()
            let notifications = MockLocalNotifications()
            Container.localNotifications.register { notifications }
            Container.unkeptMigraines.useProduction()
            Container.pendingHealthRemovals.useProduction()
            Container.healthWriteQueue.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineModelStore.useProduction()
            let health = MockHealthService()
            given(health).needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            given(health).save(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.healthService.register { health }
            let askedAt = Date(timeIntervalSince1970: 1_797_379_200 + 14 * 3_600)
            let answer = RiskQuestionAnswer(
                question: RiskQuestion(kind: PainKind.migraine.category, moment: .now(askedAt: askedAt)),
                answer: .yes,
                answeredAt: askedAt.addingTimeInterval(60 * 60)
            )
            let expected = [askedAt]

            try await Container.riskQuestionAnswerHandler().handle(answer).execute()
            try await Container.healthWriteQueue().enqueue { }
            let entries = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            let actual = entries.map(\.start)

            #expect(actual == expected)
            #expect(entries.map(\.kind) == [.migraine])
            verify(notifications).post(.any).called(.never)
            verify(health).save(.matching { $0.start == askedAt && $0.kind == .migraine }).called(.once)
            #expect(!Container.unkeptMigraines().contains(try #require(entries.first).id))
        }
    }

    @Test func aYesMoreThanAnHourLaterLogsItAtTheAnswersTime() async throws {
        try await withTestContainer {
            Container.riskQuestionAnswerHandler.useProduction()
            Container.localNotifications.register { MockLocalNotifications() }
            Container.unkeptMigraines.useProduction()
            Container.pendingHealthRemovals.useProduction()
            Container.healthWriteQueue.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineModelStore.useProduction()
            let health = MockHealthService()
            given(health).needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            given(health).save(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.healthService.register { health }
            let askedAt = Date(timeIntervalSince1970: 1_797_379_200 + 14 * 3_600)
            let answeredAt = askedAt.addingTimeInterval(60 * 60 + 1)
            let answer = RiskQuestionAnswer(
                question: RiskQuestion(kind: PainKind.migraine.category, moment: .now(askedAt: askedAt)),
                answer: .yes,
                answeredAt: answeredAt
            )
            let expected = [answeredAt]

            try await Container.riskQuestionAnswerHandler().handle(answer).execute()
            try await Container.healthWriteQueue().enqueue { }
            let actual = try await Container.migraineLogStore().entries(in: DateInterval(
                start: .distantPast,
                end: .distantFuture
            )).execute().map(\.start)

            #expect(actual == expected)
        }
    }

    @Test func aYesToTheMorningQuestionLogsItAtTheHourItNamed() async throws {
        try await withTestContainer {
            Container.riskQuestionAnswerHandler.useProduction()
            Container.localNotifications.register { MockLocalNotifications() }
            Container.unkeptMigraines.useProduction()
            Container.pendingHealthRemovals.useProduction()
            Container.healthWriteQueue.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineModelStore.useProduction()
            let health = MockHealthService()
            given(health).needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            given(health).save(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.healthService.register { health }
            let twoInTheMorning = Date(timeIntervalSince1970: 1_797_379_200 + 2 * 3_600)
            let answer = RiskQuestionAnswer(
                question: RiskQuestion(kind: PainKind.headache.category, moment: .overnight(hour: twoInTheMorning)),
                answer: .yes,
                answeredAt: twoInTheMorning.addingTimeInterval(7 * 3_600)
            )
            let expected = [twoInTheMorning]

            try await Container.riskQuestionAnswerHandler().handle(answer).execute()
            try await Container.healthWriteQueue().enqueue { }
            let actual = try await Container.migraineLogStore().entries(in: DateInterval(
                start: .distantPast,
                end: .distantFuture
            )).execute().map(\.start)

            #expect(actual == expected)
            verify(health).save(.matching { $0.start == twoInTheMorning && $0.kind == .headache }).called(.once)
        }
    }

    // Joint pain never goes to Health, as no Health type holds it.
    @Test func aYesAboutJointPainLogsItAndCopiesNothing() async throws {
        try await withTestContainer {
            Container.riskQuestionAnswerHandler.useProduction()
            Container.localNotifications.register { MockLocalNotifications() }
            Container.unkeptMigraines.useProduction()
            Container.pendingHealthRemovals.useProduction()
            Container.healthWriteQueue.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineModelStore.useProduction()
            let health = MockHealthService()
            Container.healthService.register { health }
            let askedAt = Date(timeIntervalSince1970: 1_797_379_200 + 14 * 3_600)
            let answer = RiskQuestionAnswer(
                question: RiskQuestion(kind: PainKind.jointPain(nil).category, moment: .now(askedAt: askedAt)),
                answer: .yes,
                answeredAt: askedAt
            )
            let expected = [PainKind.jointPain(nil)]

            try await Container.riskQuestionAnswerHandler().handle(answer).execute()
            try await Container.healthWriteQueue().enqueue { }
            let actual = try await Container.migraineLogStore().entries(in: DateInterval(
                start: .distantPast,
                end: .distantFuture
            )).execute().map(\.kind)

            #expect(actual == expected)
            verify(health).save(.any).called(.never)
        }
    }

    // Health not asked yet: the entry is logged, and the copy waits for the screens, which ask.
    @Test func aYesWithHealthNotAskedYetLogsItAndSavesNothing() async throws {
        try await withTestContainer {
            Container.riskQuestionAnswerHandler.useProduction()
            Container.localNotifications.register { MockLocalNotifications() }
            Container.unkeptMigraines.useProduction()
            Container.pendingHealthRemovals.useProduction()
            Container.healthWriteQueue.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineModelStore.useProduction()
            let health = MockHealthService()
            given(health).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
            Container.healthService.register { health }
            let askedAt = Date(timeIntervalSince1970: 1_797_379_200 + 14 * 3_600)
            let answer = RiskQuestionAnswer(
                question: RiskQuestion(kind: PainKind.migraine.category, moment: .now(askedAt: askedAt)),
                answer: .yes,
                answeredAt: askedAt
            )
            let expected = 1

            try await Container.riskQuestionAnswerHandler().handle(answer).execute()
            try await Container.healthWriteQueue().enqueue { }
            let actual = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute().count

            #expect(actual == expected)
            verify(health).save(.any).called(.never)
        }
    }

    @Test func aYesTheLogCannotKeepThrowsAndLeavesNothingUnkept() async throws {
        try await withTestContainer {
            Container.riskQuestionAnswerHandler.useProduction()
            let notifications = MockLocalNotifications()
            given(notifications).post(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }
            Container.unkeptMigraines.useProduction()
            Container.pendingHealthRemovals.useProduction()
            Container.healthWriteQueue.useProduction()
            let log = MockMigraineLogStore()
            given(log).entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
            given(log).append(.any).willProduce { _ in DeferredTask { throw MigraineLogError.missingDataKey }.eraseToAnyUnitOfWork() }
            Container.migraineLogStore.register { log }
            Container.migraineModelStore.useProduction()
            let health = MockHealthService()
            Container.healthService.register { health }
            let askedAt = Date(timeIntervalSince1970: 1_797_379_200 + 14 * 3_600)
            let answer = RiskQuestionAnswer(
                question: RiskQuestion(kind: PainKind.migraine.category, moment: .now(askedAt: askedAt)),
                answer: .yes,
                answeredAt: askedAt
            )
            let expected = LocalNotification(
                identifier: "unsavedYes:highMigraineRisk",
                title: "Your migraine wasn't saved",
                body: "Open Headfront to log it."
            )

            await #expect(throws: MigraineLogError.missingDataKey) {
                try await Container.riskQuestionAnswerHandler().handle(answer).execute()
            }
            try await Container.healthWriteQueue().enqueue { }

            verify(notifications).post(.value(expected)).called(.once)
            verify(health).save(.any).called(.never)
        }
    }

    // Logged with the one-tap button at 14:10, then Yes at 14:20 to the question asked at 14:00.
    @Test func aYesAfterTheKindWasLoggedNearItLogsNothingMore() async throws {
        try await withTestContainer {
            Container.riskQuestionAnswerHandler.useProduction()
            let notifications = MockLocalNotifications()
            Container.localNotifications.register { notifications }
            Container.unkeptMigraines.useProduction()
            Container.pendingHealthRemovals.useProduction()
            Container.healthWriteQueue.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineModelStore.useProduction()
            let health = MockHealthService()
            Container.healthService.register { health }
            let askedAt = Date(timeIntervalSince1970: 1_797_379_200 + 14 * 3_600)
            let logged = MigraineEntry(start: askedAt.addingTimeInterval(10 * 60), kind: .migraine)
            try await Container.migraineLogStore().append(logged).execute()
            let answer = RiskQuestionAnswer(
                question: RiskQuestion(kind: PainKind.migraine.category, moment: .now(askedAt: askedAt)),
                answer: .yes,
                answeredAt: askedAt.addingTimeInterval(20 * 60)
            )
            let expected = [logged]

            try await Container.riskQuestionAnswerHandler().handle(answer).execute()
            try await Container.healthWriteQueue().enqueue { }
            let actual = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

            #expect(actual == expected)
            verify(notifications).post(.any).called(.never)
            verify(health).save(.any).called(.never)
            #expect(!Container.unkeptMigraines().contains(answer.question.entryIdentifier))
        }
    }

    @Test func theSameYesHandledTwiceLogsOneEntry() async throws {
        try await withTestContainer {
            Container.riskQuestionAnswerHandler.useProduction()
            Container.localNotifications.register { MockLocalNotifications() }
            Container.unkeptMigraines.useProduction()
            Container.pendingHealthRemovals.useProduction()
            Container.healthWriteQueue.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineModelStore.useProduction()
            let health = MockHealthService()
            given(health).needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            given(health).save(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.healthService.register { health }
            let askedAt = Date(timeIntervalSince1970: 1_797_379_200 + 14 * 3_600)
            let answer = RiskQuestionAnswer(
                question: RiskQuestion(kind: PainKind.migraine.category, moment: .now(askedAt: askedAt)),
                answer: .yes,
                answeredAt: askedAt.addingTimeInterval(5 * 60)
            )
            let expected = [askedAt]

            try await Container.riskQuestionAnswerHandler().handle(answer).execute()
            try await Container.healthWriteQueue().enqueue { }
            try await Container.riskQuestionAnswerHandler().handle(answer).execute()
            try await Container.healthWriteQueue().enqueue { }
            let actual = try await Container.migraineLogStore().entries(in: DateInterval(
                start: .distantPast,
                end: .distantFuture
            )).execute().map(\.start)

            #expect(actual == expected)
            verify(health).save(.any).called(.once)
        }
    }

    // A second answer arriving while the first is still logging the entry the question names.
    @Test func aYesWhoseEntryIsStillBeingLoggedLogsNothing() async throws {
        try await withTestContainer {
            Container.riskQuestionAnswerHandler.useProduction()
            let notifications = MockLocalNotifications()
            Container.localNotifications.register { notifications }
            Container.unkeptMigraines.useProduction()
            Container.pendingHealthRemovals.useProduction()
            Container.healthWriteQueue.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineModelStore.useProduction()
            Container.healthService.register { MockHealthService() }
            let askedAt = Date(timeIntervalSince1970: 1_797_379_200 + 14 * 3_600)
            let question = RiskQuestion(kind: PainKind.migraine.category, moment: .now(askedAt: askedAt))
            let answer = RiskQuestionAnswer(question: question, answer: .yes, answeredAt: askedAt)
            Container.unkeptMigraines().insert(MigraineEntry(id: question.entryIdentifier, start: askedAt, kind: .migraine))

            try await Container.riskQuestionAnswerHandler().handle(answer).execute()
            let actual = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

            verify(notifications).post(.any).called(.never)
            #expect(actual.isEmpty)
            #expect(Container.unkeptMigraines().contains(question.entryIdentifier))
        }
    }

    // Backdated in History to 02:30 before the person answered the morning question about 2 AM.
    @Test func aYesToTheMorningQuestionAfterTheKindWasLoggedNearItLogsNothingMore() async throws {
        try await withTestContainer {
            Container.riskQuestionAnswerHandler.useProduction()
            Container.localNotifications.register { MockLocalNotifications() }
            Container.unkeptMigraines.useProduction()
            Container.pendingHealthRemovals.useProduction()
            Container.healthWriteQueue.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineModelStore.useProduction()
            Container.healthService.register { MockHealthService() }
            let two = Date(timeIntervalSince1970: 1_797_379_200 + 2 * 3_600)
            let logged = MigraineEntry(start: two.addingTimeInterval(30 * 60), kind: .headache)
            try await Container.migraineLogStore().append(logged).execute()
            let answer = RiskQuestionAnswer(
                question: RiskQuestion(kind: PainKind.headache.category, moment: .overnight(hour: two)),
                answer: .yes,
                answeredAt: two.addingTimeInterval(6 * 3_600)
            )
            let expected = [logged]

            try await Container.riskQuestionAnswerHandler().handle(answer).execute()
            let actual = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

            #expect(actual == expected)
        }
    }

    private static let duplicateWindowEdges: [(TimeInterval, Int)] = [
        (-2 * 3_600, 1), (2 * 3_600, 1), (-2 * 3_600 - 1, 2), (2 * 3_600 + 1, 2)
    ]

    @Test(arguments: duplicateWindowEdges)
    func anEntryTwoHoursFromTheStartHoldsTheYesBackAndOneASecondFurtherDoesNot(offset: TimeInterval, expected: Int) async throws {
        try await withTestContainer {
            Container.riskQuestionAnswerHandler.useProduction()
            Container.localNotifications.register { MockLocalNotifications() }
            Container.unkeptMigraines.useProduction()
            Container.pendingHealthRemovals.useProduction()
            Container.healthWriteQueue.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineModelStore.useProduction()
            Container.healthService.register { MockHealthService() }
            let two = Date(timeIntervalSince1970: 1_797_379_200 + 2 * 3_600)
            try await Container.migraineLogStore().append(MigraineEntry(start: two.addingTimeInterval(offset), kind: .backPain)).execute()
            let answer = RiskQuestionAnswer(
                question: RiskQuestion(kind: PainKind.backPain.category, moment: .overnight(hour: two)),
                answer: .yes,
                answeredAt: two.addingTimeInterval(6 * 3_600)
            )

            try await Container.riskQuestionAnswerHandler().handle(answer).execute()
            let actual = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute().count

            #expect(actual == expected)
        }
    }

    @Test func anEntryOfAnotherKindNearItDoesNotHoldTheYesBack() async throws {
        try await withTestContainer {
            Container.riskQuestionAnswerHandler.useProduction()
            Container.localNotifications.register { MockLocalNotifications() }
            Container.unkeptMigraines.useProduction()
            Container.pendingHealthRemovals.useProduction()
            Container.healthWriteQueue.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineModelStore.useProduction()
            Container.healthService.register { MockHealthService() }
            let askedAt = Date(timeIntervalSince1970: 1_797_379_200 + 14 * 3_600)
            try await Container.migraineLogStore().append(MigraineEntry(start: askedAt, kind: .jointPain(nil))).execute()
            let answer = RiskQuestionAnswer(
                question: RiskQuestion(kind: PainKind.backPain.category, moment: .now(askedAt: askedAt)),
                answer: .yes,
                answeredAt: askedAt
            )
            let expected = [PainKind.backPain, .jointPain(nil)]

            try await Container.riskQuestionAnswerHandler().handle(answer).execute()
            let actual = try await Container.migraineLogStore().entries(in: DateInterval(
                start: .distantPast,
                end: .distantFuture
            )).execute().map(\.kind).sorted { $0.name < $1.name }

            #expect(actual == expected)
        }
    }

    @Test func aYesWhenTheLogCannotBeReadThrowsAndLeavesNothingUnkept() async {
        await withTestContainer {
            Container.riskQuestionAnswerHandler.useProduction()
            let notifications = MockLocalNotifications()
            given(notifications).post(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.localNotifications.register { notifications }
            Container.unkeptMigraines.useProduction()
            Container.pendingHealthRemovals.useProduction()
            Container.healthWriteQueue.useProduction()
            let log = MockMigraineLogStore()
            given(log).entries(in: .any).willProduce { _ in DeferredTask { throw MigraineLogError.cannotFetch }.eraseToAnyUnitOfWork() }
            Container.migraineLogStore.register { log }
            Container.migraineModelStore.useProduction()
            Container.healthService.register { MockHealthService() }
            let askedAt = Date(timeIntervalSince1970: 1_797_379_200 + 14 * 3_600)
            let question = RiskQuestion(kind: PainKind.migraine.category, moment: .now(askedAt: askedAt))
            let answer = RiskQuestionAnswer(question: question, answer: .yes, answeredAt: askedAt)
            let expected = LocalNotification(
                identifier: "unsavedYes:highMigraineRisk",
                title: "Your migraine wasn't saved",
                body: "Open Headfront to log it."
            )

            await #expect(throws: MigraineLogError.cannotFetch) {
                try await Container.riskQuestionAnswerHandler().handle(answer).execute()
            }

            verify(notifications).post(.value(expected)).called(.once)
            verify(log).append(.any).called(.never)
            #expect(!Container.unkeptMigraines().contains(question.entryIdentifier))
        }
    }

    @Test func aNoIsKeptSealedAtTheWholeHourOfTheQuestion() async throws {
        try await withTestContainer {
            Container.riskQuestionAnswerHandler.useProduction()
            Container.localNotifications.register { MockLocalNotifications() }
            Container.unkeptMigraines.useProduction()
            Container.pendingHealthRemovals.useProduction()
            Container.healthWriteQueue.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineModelStore.useProduction()
            Container.healthService.register { MockHealthService() }
            let fourteen = Date(timeIntervalSince1970: 1_797_379_200 + 14 * 3_600)
            let answer = RiskQuestionAnswer(
                question: RiskQuestion(kind: PainKind.migraine.category, moment: .now(askedAt: fourteen.addingTimeInterval(20 * 60))),
                answer: .no,
                answeredAt: fourteen.addingTimeInterval(30 * 60)
            )
            let expected = [PainKind.migraine.category: [fourteen]]

            try await Container.riskQuestionAnswerHandler().handle(answer).execute()
            let actual = try await Container.migraineModelStore().negativeAnswers().execute()
            let logged = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

            #expect(actual == expected)
            #expect(logged.isEmpty)
        }
    }

    @Test func aNoToTheMorningQuestionIsKeptAtTheHourItNamed() async throws {
        try await withTestContainer {
            Container.riskQuestionAnswerHandler.useProduction()
            Container.localNotifications.register { MockLocalNotifications() }
            Container.unkeptMigraines.useProduction()
            Container.pendingHealthRemovals.useProduction()
            Container.healthWriteQueue.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineModelStore.useProduction()
            Container.healthService.register { MockHealthService() }
            let two = Date(timeIntervalSince1970: 1_797_379_200 + 2 * 3_600)
            let answer = RiskQuestionAnswer(
                question: RiskQuestion(kind: PainKind.backPain.category, moment: .overnight(hour: two)),
                answer: .no,
                answeredAt: two.addingTimeInterval(6 * 3_600)
            )
            let expected = [PainKind.backPain.category: [two]]

            try await Container.riskQuestionAnswerHandler().handle(answer).execute()
            let actual = try await Container.migraineModelStore().negativeAnswers().execute()

            #expect(actual == expected)
        }
    }

    @Test func aNoTheStoreCannotKeepThrowsItsError() async throws {
        await withTestContainer {
            Container.riskQuestionAnswerHandler.useProduction()
            let notifications = MockLocalNotifications()
            Container.localNotifications.register { notifications }
            Container.unkeptMigraines.useProduction()
            Container.pendingHealthRemovals.useProduction()
            Container.healthWriteQueue.useProduction()
            Container.migraineLogStore.useProduction()
            let store = MockMigraineModelStore()
            given(store).keepNegativeAnswer(at: .any, of: .any).willProduce { _, _ in
                DeferredTask { throw MigraineModelStoreError.cannotRead }.eraseToAnyUnitOfWork()
            }
            Container.migraineModelStore.register { store }
            Container.healthService.register { MockHealthService() }
            let two = Date(timeIntervalSince1970: 1_797_379_200 + 2 * 3_600)
            let answer = RiskQuestionAnswer(
                question: RiskQuestion(kind: PainKind.migraine.category, moment: .overnight(hour: two)),
                answer: .no,
                answeredAt: two
            )

            await #expect(throws: MigraineModelStoreError.cannotRead) {
                try await Container.riskQuestionAnswerHandler().handle(answer).execute()
            }

            verify(notifications).post(.any).called(.never)
        }
    }
}
