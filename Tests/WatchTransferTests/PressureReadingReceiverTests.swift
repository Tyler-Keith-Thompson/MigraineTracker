import Afluent
import BarometerService
import DependencyInjection
import Foundation
import Mockable
import PressureHistory
import Testing
import WatchTransfer

// The iPhone's receiver of the watch barometer's readings against the real pressure history, kept in
// memory, or a mocked one where a test steers a failure or pins a call.
@Suite(.timeLimit(.minutes(1)))
struct PressureReadingReceiverTests {
    @Test func theWatchsReadingsReachTheHistory() async throws {
        try await withTestContainer {
            Container.pressureReadingReceiver.useProduction()
            Container.pressureHistoryStore.useProduction()
            let minute = Date(timeIntervalSince1970: 1_797_346_800)
            let readings = [
                PressureReading(pressure: Measurement(value: 84.36, unit: .kilopascals), timestamp: minute, source: .barometer),
                PressureReading(pressure: Measurement(value: 84.35, unit: .kilopascals), timestamp: minute.addingTimeInterval(60), source: .barometer)
            ]
            let expected = readings

            let sut = Container.pressureReadingReceiver()
            await sut.receive(PressureReadingBatch(readings: readings))
            let actual = try await Container.pressureHistoryStore().readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

            #expect(actual == expected)
        }
    }

    @Test func theSameBatchSentTwiceIsKeptOnce() async throws {
        try await withTestContainer {
            Container.pressureReadingReceiver.useProduction()
            Container.pressureHistoryStore.useProduction()
            let minute = Date(timeIntervalSince1970: 1_797_346_800.25)
            let readings = [
                PressureReading(pressure: Measurement(value: 84.36, unit: .kilopascals), timestamp: minute, source: .barometer),
                PressureReading(
                    pressure: Measurement(value: 84.351, unit: .kilopascals),
                    timestamp: minute.addingTimeInterval(60.5),
                    source: .barometer
                )
            ]
            let expected = readings

            let sut = Container.pressureReadingReceiver()
            await sut.receive(PressureReadingBatch(readings: readings))
            await sut.receive(PressureReadingBatch(readings: readings))
            let actual = try await Container.pressureHistoryStore().readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

            #expect(actual == expected)
        }
    }

    @Test func aBatchThatOverlapsOneKeptBeforeAddsOnlyItsNewReadings() async throws {
        try await withTestContainer {
            Container.pressureReadingReceiver.useProduction()
            Container.pressureHistoryStore.useProduction()
            let minute = Date(timeIntervalSince1970: 1_797_346_800)
            let readings = (0 ..< 3).map { minutes in
                PressureReading(
                    pressure: Measurement(value: 84.36, unit: .kilopascals),
                    timestamp: minute.addingTimeInterval(Double(minutes) * 60),
                    source: .barometer
                )
            }
            let expected = readings

            let sut = Container.pressureReadingReceiver()
            await sut.receive(PressureReadingBatch(readings: Array(readings[0 ..< 2])))
            await sut.receive(PressureReadingBatch(readings: Array(readings[1 ..< 3])))
            let actual = try await Container.pressureHistoryStore().readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

            #expect(actual == expected)
        }
    }

    @Test func aReadingTwiceInOneBatchIsKeptOnce() async throws {
        try await withTestContainer {
            Container.pressureReadingReceiver.useProduction()
            Container.pressureHistoryStore.useProduction()
            let reading = PressureReading(
                pressure: Measurement(value: 84.36, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_346_800),
                source: .barometer
            )
            let expected = [reading]

            let sut = Container.pressureReadingReceiver()
            await sut.receive(PressureReadingBatch(readings: [reading, reading]))
            let actual = try await Container.pressureHistoryStore().readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

            #expect(actual == expected)
        }
    }

    // The phone's own reading at the same moment differs from the watch's in pressure and location,
    // and a weather reading in source, so neither hides the watch's.
    @Test func otherReadingsAtTheSameMomentDontHideTheWatchs() async throws {
        try await withTestContainer {
            Container.pressureReadingReceiver.useProduction()
            Container.pressureHistoryStore.useProduction()
            let minute = Date(timeIntervalSince1970: 1_797_346_800)
            let watch = PressureReading(pressure: Measurement(value: 84.36, unit: .kilopascals), timestamp: minute, source: .barometer)
            let phone = PressureReading(pressure: Measurement(value: 84.31, unit: .kilopascals), timestamp: minute, source: .barometer)
            let weather = PressureReading(pressure: Measurement(value: 84.36, unit: .kilopascals), timestamp: minute, source: .weather)
            try await Container.pressureHistoryStore().append([phone, weather]).execute()
            let expected: Set = [watch, phone, weather]

            let sut = Container.pressureReadingReceiver()
            await sut.receive(PressureReadingBatch(readings: [watch]))
            let actual = try await Container.pressureHistoryStore().readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

            #expect(Set(actual) == expected)
            #expect(actual.count == expected.count)
        }
    }

    @Test func theHistoryIsReadOverTheBatchsSpan() async {
        await withTestContainer {
            Container.pressureReadingReceiver.useProduction()
            let history = MockPressureHistoryStore()
            given(history).readings(in: .any).willProduce { _ in DeferredTask { [] }.eraseToAnyUnitOfWork() }
            given(history).append(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.pressureHistoryStore.register { history }
            let minute = Date(timeIntervalSince1970: 1_797_346_800)
            let readings = [
                PressureReading(
                    pressure: Measurement(value: 84.36, unit: .kilopascals),
                    timestamp: minute.addingTimeInterval(120),
                    source: .barometer
                ),
                PressureReading(pressure: Measurement(value: 84.36, unit: .kilopascals), timestamp: minute, source: .barometer),
                PressureReading(pressure: Measurement(value: 84.36, unit: .kilopascals), timestamp: minute.addingTimeInterval(60), source: .barometer)
            ]
            let expected = DateInterval(start: minute, end: minute.addingTimeInterval(120))

            let sut = Container.pressureReadingReceiver()
            await sut.receive(PressureReadingBatch(readings: readings))

            verify(history).readings(in: .value(expected)).called(.once)
        }
    }

    @Test func anEmptyBatchNeitherReadsNorWritesTheHistory() async {
        await withTestContainer {
            Container.pressureReadingReceiver.useProduction()
            let history = MockPressureHistoryStore()
            Container.pressureHistoryStore.register { history }

            let sut = Container.pressureReadingReceiver()
            await sut.receive(PressureReadingBatch(readings: []))

            verify(history).readings(in: .any).called(.never)
            verify(history).append(.any).called(.never)
        }
    }

    @Test func aBatchTheHistoryHoldsAlreadyWritesNothing() async {
        await withTestContainer {
            Container.pressureReadingReceiver.useProduction()
            let reading = PressureReading(
                pressure: Measurement(value: 84.36, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_346_800),
                source: .barometer
            )
            let history = MockPressureHistoryStore()
            given(history).readings(in: .any).willProduce { _ in DeferredTask { [reading] }.eraseToAnyUnitOfWork() }
            Container.pressureHistoryStore.register { history }

            let sut = Container.pressureReadingReceiver()
            await sut.receive(PressureReadingBatch(readings: [reading]))

            verify(history).append(.any).called(.never)
        }
    }

    @Test func aBatchIsNotKeptWhenTheHistoryCannotBeReadToLookForIt() async {
        await withTestContainer {
            Container.pressureReadingReceiver.useProduction()
            let reading = PressureReading(
                pressure: Measurement(value: 84.36, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_346_800),
                source: .barometer
            )
            let history = MockPressureHistoryStore()
            given(history).readings(in: .any).willProduce { _ in
                DeferredTask<[PressureReading]> { throw PressureHistoryError.cannotFetch }.eraseToAnyUnitOfWork()
            }
            Container.pressureHistoryStore.register { history }

            let sut = Container.pressureReadingReceiver()
            await sut.receive(PressureReadingBatch(readings: [reading]))

            verify(history).append(.any).called(.never)
        }
    }

    @Test func aBatchTheHistoryCouldNotKeepDoesNotStopTheNextOne() async {
        await withTestContainer {
            Container.pressureReadingReceiver.useProduction()
            let minute = Date(timeIntervalSince1970: 1_797_346_800)
            let first = PressureReading(pressure: Measurement(value: 84.36, unit: .kilopascals), timestamp: minute, source: .barometer)
            let second = PressureReading(
                pressure: Measurement(value: 84.35, unit: .kilopascals),
                timestamp: minute.addingTimeInterval(60),
                source: .barometer
            )
            let history = MockPressureHistoryStore()
            given(history).readings(in: .any).willProduce { _ in DeferredTask { [] }.eraseToAnyUnitOfWork() }
            given(history).append(.any).willProduce { _ in
                DeferredTask { throw PressureHistoryError.cannotSave }.eraseToAnyUnitOfWork()
            }
            Container.pressureHistoryStore.register { history }

            let sut = Container.pressureReadingReceiver()
            await sut.receive(PressureReadingBatch(readings: [first]))
            await sut.receive(PressureReadingBatch(readings: [second]))

            verify(history).append(.value([first])).called(.once)
            verify(history).append(.value([second])).called(.once)
        }
    }

    // A write cut short counts as one that failed: the batch is dropped, the call returns, and the
    // receiver goes on.
    @Test func aBatchWhoseWriteIsCancelledIsDroppedAndTheNextOneIsKept() async {
        await withTestContainer {
            Container.pressureReadingReceiver.useProduction()
            let minute = Date(timeIntervalSince1970: 1_797_346_800)
            let first = PressureReading(pressure: Measurement(value: 84.36, unit: .kilopascals), timestamp: minute, source: .barometer)
            let second = PressureReading(
                pressure: Measurement(value: 84.35, unit: .kilopascals),
                timestamp: minute.addingTimeInterval(60),
                source: .barometer
            )
            let history = MockPressureHistoryStore()
            given(history).readings(in: .any).willProduce { _ in DeferredTask { [] }.eraseToAnyUnitOfWork() }
            given(history)
                .append(.any)
                .willProduce { _ in DeferredTask { throw CancellationError() }.eraseToAnyUnitOfWork() }
                .append(.any)
                .willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.pressureHistoryStore.register { history }

            let sut = Container.pressureReadingReceiver()
            await sut.receive(PressureReadingBatch(readings: [first]))
            await sut.receive(PressureReadingBatch(readings: [second]))

            verify(history).append(.value([first])).called(.once)
            verify(history).append(.value([second])).called(.once)
        }
    }
}
