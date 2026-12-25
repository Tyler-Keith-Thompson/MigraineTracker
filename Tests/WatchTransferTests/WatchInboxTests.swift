import Afluent
import BarometerService
import DependencyInjection
import Foundation
import MigraineLog
import Mockable
import PressureHistory
import RiskQuestionModule
import Testing
import WatchMovement
import WatchTransfer

// The iPhone's one reader of the watch's deliveries, with the session and both receivers mocked, or
// the readings receiver real over a mocked history where a test holds a delivery up: each test yields
// what the watch sent into the session's stream and finishes it, so `run` returns once it has handed
// everything on.
@Suite(.timeLimit(.minutes(1)))
struct WatchInboxTests {
    @Test func runningActivatesTheSessionOnce() async {
        await withTestContainer {
            Container.watchInbox.useProduction()
            let (deliveries, delivery) = AsyncStream<[String: Data]>.makeStream()
            delivery.finish()
            let session = MockWatchSession()
            given(session).activate().willReturn()
            given(session).receivedUserInfo.willReturn(deliveries)
            Container.watchSession.register { session }
            Container.migraineReceiver.register { MockMigraineReceiver() }
            Container.pressureReadingReceiver.register { MockPressureReadingReceiver() }
            Container.movementHourReceiver.register { MockMovementHourReceiver() }
            Container.watchRiskQuestionAnswerHandler.register { MockRiskQuestionAnswerHandler() }

            let sut = Container.watchInbox()
            await sut.run()

            verify(session).activate().called(.once)
        }
    }

    @Test func aBatchOfReadingsGoesToTheReadingsReceiverAlone() async {
        await withTestContainer {
            Container.watchInbox.useProduction()
            let batch = PressureReadingBatch(readings: [
                PressureReading(
                    pressure: Measurement(value: 84.36, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_346_800),
                    source: .barometer
                )
            ])
            let (deliveries, delivery) = AsyncStream<[String: Data]>.makeStream()
            delivery.yield(batch.userInfo)
            delivery.finish()
            let session = MockWatchSession()
            given(session).activate().willReturn()
            given(session).receivedUserInfo.willReturn(deliveries)
            Container.watchSession.register { session }
            let migraines = MockMigraineReceiver()
            let readings = MockPressureReadingReceiver()
            given(readings).receive(.any).willReturn()
            Container.migraineReceiver.register { migraines }
            Container.pressureReadingReceiver.register { readings }
            Container.movementHourReceiver.register { MockMovementHourReceiver() }
            Container.watchRiskQuestionAnswerHandler.register { MockRiskQuestionAnswerHandler() }

            let sut = Container.watchInbox()
            await sut.run()

            verify(readings).receive(.value(batch)).called(.once)
            verify(migraines).receive(.any).called(.never)
        }
    }

    @Test func hoursOfMovementGoToTheMovementReceiverAlone() async {
        await withTestContainer {
            Container.watchInbox.useProduction()
            let batch = MovementHourBatch(hours: [
                MovementHour(
                    start: Date(timeIntervalSince1970: 1_797_346_800),
                    recordedSeconds: 3_600,
                    meanMovement: 24.5,
                    stillMinutes: 12,
                    isWorn: true
                )
            ])
            let (deliveries, delivery) = AsyncStream<[String: Data]>.makeStream()
            delivery.yield(batch.userInfo)
            delivery.finish()
            let session = MockWatchSession()
            given(session).activate().willReturn()
            given(session).receivedUserInfo.willReturn(deliveries)
            Container.watchSession.register { session }
            let migraines = MockMigraineReceiver()
            let readings = MockPressureReadingReceiver()
            let movements = MockMovementHourReceiver()
            given(movements).receive(.any).willReturn()
            Container.migraineReceiver.register { migraines }
            Container.pressureReadingReceiver.register { readings }
            Container.movementHourReceiver.register { movements }
            Container.watchRiskQuestionAnswerHandler.register { MockRiskQuestionAnswerHandler() }

            let sut = Container.watchInbox()
            await sut.run()

            verify(movements).receive(.value(batch)).called(.once)
            verify(migraines).receive(.any).called(.never)
            verify(readings).receive(.any).called(.never)
        }
    }

    @Test func movementThatDoesntReadIsDroppedAndTheNextDeliveryStillGoesOn() async {
        await withTestContainer {
            Container.watchInbox.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_700_000_000))
            let (deliveries, delivery) = AsyncStream<[String: Data]>.makeStream()
            delivery.yield(["movementHours": Data([1, 2, 3])])
            delivery.yield(entry.userInfo)
            delivery.finish()
            let session = MockWatchSession()
            given(session).activate().willReturn()
            given(session).receivedUserInfo.willReturn(deliveries)
            Container.watchSession.register { session }
            let migraines = MockMigraineReceiver()
            given(migraines).receive(.any).willReturn()
            let movements = MockMovementHourReceiver()
            Container.migraineReceiver.register { migraines }
            Container.pressureReadingReceiver.register { MockPressureReadingReceiver() }
            Container.movementHourReceiver.register { movements }
            Container.watchRiskQuestionAnswerHandler.register { MockRiskQuestionAnswerHandler() }

            let sut = Container.watchInbox()
            await sut.run()

            verify(movements).receive(.any).called(.never)
            verify(migraines).receive(.any).called(.once)
            verify(migraines).receive(.value(entry.userInfo)).called(.once)
        }
    }

    @Test func aMigraineGoesToTheMigraineReceiverAlone() async {
        await withTestContainer {
            Container.watchInbox.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_700_000_000))
            let (deliveries, delivery) = AsyncStream<[String: Data]>.makeStream()
            delivery.yield(entry.userInfo)
            delivery.finish()
            let session = MockWatchSession()
            given(session).activate().willReturn()
            given(session).receivedUserInfo.willReturn(deliveries)
            Container.watchSession.register { session }
            let migraines = MockMigraineReceiver()
            given(migraines).receive(.any).willReturn()
            let readings = MockPressureReadingReceiver()
            Container.migraineReceiver.register { migraines }
            Container.pressureReadingReceiver.register { readings }
            Container.movementHourReceiver.register { MockMovementHourReceiver() }
            Container.watchRiskQuestionAnswerHandler.register { MockRiskQuestionAnswerHandler() }

            let sut = Container.watchInbox()
            await sut.run()

            verify(migraines).receive(.value(entry.userInfo)).called(.once)
            verify(readings).receive(.any).called(.never)
        }
    }

    // Anything without a batch's key is the migraine receiver's to read or drop.
    @Test func userInfoThatHoldsNeitherGoesToTheMigraineReceiver() async {
        await withTestContainer {
            Container.watchInbox.useProduction()
            let userInfo: [String: Data] = ["later": Data([1])]
            let (deliveries, delivery) = AsyncStream<[String: Data]>.makeStream()
            delivery.yield(userInfo)
            delivery.finish()
            let session = MockWatchSession()
            given(session).activate().willReturn()
            given(session).receivedUserInfo.willReturn(deliveries)
            Container.watchSession.register { session }
            let migraines = MockMigraineReceiver()
            given(migraines).receive(.any).willReturn()
            Container.migraineReceiver.register { migraines }
            Container.pressureReadingReceiver.register { MockPressureReadingReceiver() }
            Container.movementHourReceiver.register { MockMovementHourReceiver() }
            Container.watchRiskQuestionAnswerHandler.register { MockRiskQuestionAnswerHandler() }

            let sut = Container.watchInbox()
            await sut.run()

            verify(migraines).receive(.value(userInfo)).called(.once)
        }
    }

    @Test func aBatchThatDoesntReadIsDroppedAndTheNextDeliveryStillGoesOn() async {
        await withTestContainer {
            Container.watchInbox.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_700_000_000))
            let (deliveries, delivery) = AsyncStream<[String: Data]>.makeStream()
            delivery.yield(["barometerReadings": Data([1, 2, 3])])
            delivery.yield(entry.userInfo)
            delivery.finish()
            let session = MockWatchSession()
            given(session).activate().willReturn()
            given(session).receivedUserInfo.willReturn(deliveries)
            Container.watchSession.register { session }
            let migraines = MockMigraineReceiver()
            given(migraines).receive(.any).willReturn()
            let readings = MockPressureReadingReceiver()
            Container.migraineReceiver.register { migraines }
            Container.pressureReadingReceiver.register { readings }
            Container.movementHourReceiver.register { MockMovementHourReceiver() }
            Container.watchRiskQuestionAnswerHandler.register { MockRiskQuestionAnswerHandler() }

            let sut = Container.watchInbox()
            await sut.run()

            verify(readings).receive(.any).called(.never)
            verify(migraines).receive(.any).called(.once)
            verify(migraines).receive(.value(entry.userInfo)).called(.once)
        }
    }

    @Test func deliveriesAreHandedOnInTheOrderTheyArrived() async {
        await withTestContainer {
            Container.watchInbox.useProduction()
            let first = MigraineEntry(start: Date(timeIntervalSince1970: 1_700_000_000))
            let batch = PressureReadingBatch(readings: [
                PressureReading(
                    pressure: Measurement(value: 84.36, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_346_800),
                    source: .barometer
                )
            ])
            let last = MigraineEntry(start: Date(timeIntervalSince1970: 1_700_000_060))
            let (deliveries, delivery) = AsyncStream<[String: Data]>.makeStream()
            delivery.yield(first.userInfo)
            delivery.yield(batch.userInfo)
            delivery.yield(last.userInfo)
            delivery.finish()
            let session = MockWatchSession()
            given(session).activate().willReturn()
            given(session).receivedUserInfo.willReturn(deliveries)
            Container.watchSession.register { session }
            let (handed, hand) = AsyncStream<String>.makeStream()
            let migraines = MockMigraineReceiver()
            given(migraines).receive(.any).willProduce { userInfo in
                hand.yield(userInfo == first.userInfo ? "first" : "last")
            }
            let readings = MockPressureReadingReceiver()
            given(readings).receive(.any).willProduce { _ in hand.yield("batch") }
            Container.migraineReceiver.register { migraines }
            Container.pressureReadingReceiver.register { readings }
            Container.movementHourReceiver.register { MockMovementHourReceiver() }
            Container.watchRiskQuestionAnswerHandler.register { MockRiskQuestionAnswerHandler() }
            let expected = ["first", "batch", "last"]

            let sut = Container.watchInbox()
            await sut.run()
            hand.finish()
            var actual: [String] = []
            for await name in handed {
                actual.append(name)
            }

            #expect(actual == expected)
        }
    }

    // Two copies of a migraine that arrive together must not both find the log without it, so the
    // next delivery waits until the one before is kept. The batch's history read is held at a gate.
    @Test func eachDeliveryWaitsUntilTheOneBeforeItIsKept() async throws {
        try await withTestContainer {
            Container.watchInbox.useProduction()
            Container.pressureReadingReceiver.useProduction()
            let batch = PressureReadingBatch(readings: [
                PressureReading(
                    pressure: Measurement(value: 84.36, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_346_800),
                    source: .barometer
                )
            ])
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_700_000_000))
            let (deliveries, delivery) = AsyncStream<[String: Data]>.makeStream()
            delivery.yield(batch.userInfo)
            delivery.yield(entry.userInfo)
            delivery.finish()
            let session = MockWatchSession()
            given(session).activate().willReturn()
            given(session).receivedUserInfo.willReturn(deliveries)
            Container.watchSession.register { session }
            let reading = SingleValueSubject<Void>()
            let gate = SingleValueSubject<Void>()
            let history = MockPressureHistoryStore()
            given(history).readings(in: .any).willProduce { _ in
                DeferredTask {
                    try? reading.send()
                    try await gate.execute()
                    return []
                }.eraseToAnyUnitOfWork()
            }
            given(history).append(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.pressureHistoryStore.register { history }
            let migraines = MockMigraineReceiver()
            given(migraines).receive(.any).willReturn()
            Container.migraineReceiver.register { migraines }
            Container.movementHourReceiver.register { MockMovementHourReceiver() }
            Container.watchRiskQuestionAnswerHandler.register { MockRiskQuestionAnswerHandler() }

            let sut = Container.watchInbox()
            let running = Task { await sut.run() }
            try await reading.execute()
            verify(migraines).receive(.any).called(.never)
            try gate.send()
            await running.value

            verify(history).append(.value(batch.readings)).called(.once)
            verify(migraines).receive(.value(entry.userInfo)).called(.once)
        }
    }

    // A No tapped on the watch goes to the handler a No tapped on the iPhone goes to, which keeps
    // it at the hour asked about (MigraineRiskService's RiskQuestionAnswerHandler).
    @Test func anAnswerFromTheWatchGoesToTheAnswerHandlerAlone() async throws {
        try await withTestContainer {
            Container.watchInbox.useProduction()
            let answer = RiskQuestionAnswer(
                question: RiskQuestion(kind: PainKind.migraine.category, moment: .now(askedAt: Date(timeIntervalSince1970: 1_797_346_800))),
                answer: .no,
                answeredAt: Date(timeIntervalSince1970: 1_797_346_860)
            )
            let (deliveries, delivery) = AsyncStream<[String: Data]>.makeStream()
            delivery.yield(try answer.userInfo())
            delivery.finish()
            let session = MockWatchSession()
            given(session).activate().willReturn()
            given(session).receivedUserInfo.willReturn(deliveries)
            Container.watchSession.register { session }
            let migraines = MockMigraineReceiver()
            let readings = MockPressureReadingReceiver()
            let answers = MockRiskQuestionAnswerHandler()
            given(answers).handle(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.migraineReceiver.register { migraines }
            Container.pressureReadingReceiver.register { readings }
            Container.movementHourReceiver.register { MockMovementHourReceiver() }
            Container.watchRiskQuestionAnswerHandler.register { answers }

            let sut = Container.watchInbox()
            await sut.run()

            verify(answers).handle(.value(answer)).called(.once)
            verify(migraines).receive(.any).called(.never)
            verify(readings).receive(.any).called(.never)
        }
    }

    @Test func anAnswerThatDoesntReadIsDroppedAndTheNextDeliveryStillGoesOn() async {
        await withTestContainer {
            Container.watchInbox.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_700_000_000))
            let (deliveries, delivery) = AsyncStream<[String: Data]>.makeStream()
            delivery.yield(["riskQuestionAnswer": Data("not json".utf8)])
            delivery.yield(entry.userInfo)
            delivery.finish()
            let session = MockWatchSession()
            given(session).activate().willReturn()
            given(session).receivedUserInfo.willReturn(deliveries)
            Container.watchSession.register { session }
            let migraines = MockMigraineReceiver()
            given(migraines).receive(.any).willReturn()
            let answers = MockRiskQuestionAnswerHandler()
            Container.migraineReceiver.register { migraines }
            Container.pressureReadingReceiver.register { MockPressureReadingReceiver() }
            Container.movementHourReceiver.register { MockMovementHourReceiver() }
            Container.watchRiskQuestionAnswerHandler.register { answers }

            let sut = Container.watchInbox()
            await sut.run()

            verify(answers).handle(.any).called(.never)
            verify(migraines).receive(.any).called(.once)
            verify(migraines).receive(.value(entry.userInfo)).called(.once)
        }
    }

    @Test func anAnswerTheHandlerCouldntKeepIsDroppedAndTheNextDeliveryStillGoesOn() async throws {
        try await withTestContainer {
            Container.watchInbox.useProduction()
            let answer = RiskQuestionAnswer(
                question: RiskQuestion(kind: PainKind.headache.category, moment: .overnight(hour: Date(timeIntervalSince1970: 1_797_346_800))),
                answer: .no,
                answeredAt: Date(timeIntervalSince1970: 1_797_350_400)
            )
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_700_000_000))
            let (deliveries, delivery) = AsyncStream<[String: Data]>.makeStream()
            delivery.yield(try answer.userInfo())
            delivery.yield(entry.userInfo)
            delivery.finish()
            let session = MockWatchSession()
            given(session).activate().willReturn()
            given(session).receivedUserInfo.willReturn(deliveries)
            Container.watchSession.register { session }
            let migraines = MockMigraineReceiver()
            given(migraines).receive(.any).willReturn()
            let answers = MockRiskQuestionAnswerHandler()
            given(answers).handle(.any).willProduce { _ in DeferredTask { throw MigraineLogError.cannotSave }.eraseToAnyUnitOfWork() }
            Container.migraineReceiver.register { migraines }
            Container.pressureReadingReceiver.register { MockPressureReadingReceiver() }
            Container.movementHourReceiver.register { MockMovementHourReceiver() }
            Container.watchRiskQuestionAnswerHandler.register { answers }

            let sut = Container.watchInbox()
            await sut.run()

            verify(answers).handle(.value(answer)).called(.once)
            verify(migraines).receive(.value(entry.userInfo)).called(.once)
        }
    }

    // With no handler registered, as in a program that never registers one, an answer is dropped
    // and the inbox goes on.
    @Test func withNoHandlerRegisteredAnAnswerIsDroppedAndTheNextDeliveryStillGoesOn() async throws {
        try await withTestContainer {
            Container.watchInbox.useProduction()
            Container.watchRiskQuestionAnswerHandler.useProduction()
            let answer = RiskQuestionAnswer(
                question: RiskQuestion(kind: PainKind.migraine.category, moment: .now(askedAt: Date(timeIntervalSince1970: 1_797_346_800))),
                answer: .no,
                answeredAt: Date(timeIntervalSince1970: 1_797_346_860)
            )
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_700_000_000))
            let (deliveries, delivery) = AsyncStream<[String: Data]>.makeStream()
            delivery.yield(try answer.userInfo())
            delivery.yield(entry.userInfo)
            delivery.finish()
            let session = MockWatchSession()
            given(session).activate().willReturn()
            given(session).receivedUserInfo.willReturn(deliveries)
            Container.watchSession.register { session }
            let migraines = MockMigraineReceiver()
            given(migraines).receive(.any).willReturn()
            Container.migraineReceiver.register { migraines }
            Container.movementHourReceiver.register { MockMovementHourReceiver() }
            Container.pressureReadingReceiver.register { MockPressureReadingReceiver() }

            let sut = Container.watchInbox()
            await sut.run()

            verify(migraines).receive(.any).called(.once)
            verify(migraines).receive(.value(entry.userInfo)).called(.once)
        }
    }
}
