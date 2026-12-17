import Afluent
import BarometerService
import DependencyInjection
import Foundation
import Mockable
import Testing
import WatchTransfer

// The watch's recorder with the watch session mocked: each test yields the barometer's readings into
// a stream and finishes it, so `record` returns once every batch has been handed to the session,
// which yields each transfer's user info into a stream the test reads afterwards.
@Suite(.timeLimit(.minutes(1)))
struct BarometerRecorderTests {
    @Test func theFirstReadingOfEachMinuteGoesToThePhone() async throws {
        try await withTestContainer {
            Container.barometerRecorder.useProduction()
            let (transfers, transfer) = AsyncStream<[String: Data]>.makeStream()
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { userInfo in
                DeferredTask { transfer.yield(userInfo) }.eraseToAnyUnitOfWork()
            }
            Container.watchSession.register { session }
            let minute = Date(timeIntervalSince1970: 1_797_346_800)
            let readings = [0, 1, 59, 60, 61, 125].map { seconds in
                PressureReading(
                    pressure: Measurement(value: 84.36, unit: .kilopascals),
                    timestamp: minute.addingTimeInterval(seconds),
                    source: .barometer
                )
            }
            let (stream, barometer) = AsyncStream<PressureReading>.makeStream()
            for reading in readings {
                barometer.yield(reading)
            }
            barometer.finish()
            let expected = [PressureReadingBatch(readings: [readings[0], readings[3], readings[5]])]

            let sut = Container.barometerRecorder()
            await sut.record(stream)
            transfer.finish()
            var actual: [PressureReadingBatch] = []
            for await userInfo in transfers {
                actual.append(try PressureReadingBatch(userInfo: userInfo))
            }

            #expect(actual == expected)
        }
    }

    @Test func readingsGoTenToATransferAndTheRestWhenTheReadingsEnd() async throws {
        try await withTestContainer {
            Container.barometerRecorder.useProduction()
            let (transfers, transfer) = AsyncStream<[String: Data]>.makeStream()
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { userInfo in
                DeferredTask { transfer.yield(userInfo) }.eraseToAnyUnitOfWork()
            }
            Container.watchSession.register { session }
            let minute = Date(timeIntervalSince1970: 1_797_346_800)
            let readings = (0 ..< 23).map { minutes in
                PressureReading(
                    pressure: Measurement(value: 84 + Double(minutes) / 100, unit: .kilopascals),
                    timestamp: minute.addingTimeInterval(Double(minutes) * 60),
                    source: .barometer
                )
            }
            let (stream, barometer) = AsyncStream<PressureReading>.makeStream()
            for reading in readings {
                barometer.yield(reading)
            }
            barometer.finish()
            let expected = [
                PressureReadingBatch(readings: Array(readings[0 ..< 10])),
                PressureReadingBatch(readings: Array(readings[10 ..< 20])),
                PressureReadingBatch(readings: Array(readings[20 ..< 23]))
            ]

            let sut = Container.barometerRecorder()
            await sut.record(stream)
            transfer.finish()
            var actual: [PressureReadingBatch] = []
            for await userInfo in transfers {
                actual.append(try PressureReadingBatch(userInfo: userInfo))
            }

            #expect(actual == expected)
        }
    }

    @Test func noReadingsSendNothing() async {
        await withTestContainer {
            Container.barometerRecorder.useProduction()
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let (stream, barometer) = AsyncStream<PressureReading>.makeStream()
            barometer.finish()

            let sut = Container.barometerRecorder()
            await sut.record(stream)

            verify(session).transferUserInfo(.any).called(.never)
        }
    }

    // The screen cancels its recording as the app leaves the front, and ends the readings then.
    @Test func readingsOfARecordingWhoseTaskWasCancelledStillGo() async throws {
        try await withTestContainer {
            Container.barometerRecorder.useProduction()
            let (transfers, transfer) = AsyncStream<[String: Data]>.makeStream()
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { userInfo in
                DeferredTask { transfer.yield(userInfo) }.eraseToAnyUnitOfWork()
            }
            Container.watchSession.register { session }
            let reading = PressureReading(
                pressure: Measurement(value: 84.36, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_346_800),
                source: .barometer
            )
            let (stream, barometer) = AsyncStream<PressureReading>.makeStream()
            let expected = [PressureReadingBatch(readings: [reading])]

            let sut = Container.barometerRecorder()
            let recording = Task { await sut.record(stream) }
            recording.cancel()
            barometer.yield(reading)
            barometer.finish()
            await recording.value
            transfer.finish()
            var actual: [PressureReadingBatch] = []
            for await userInfo in transfers {
                actual.append(try PressureReadingBatch(userInfo: userInfo))
            }

            #expect(actual == expected)
        }
    }

    @Test func aTransferThatFailsDoesNotStopTheNextBatch() async {
        await withTestContainer {
            Container.barometerRecorder.useProduction()
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in
                DeferredTask { throw WatchSessionError.notActivated }.eraseToAnyUnitOfWork()
            }
            Container.watchSession.register { session }
            let minute = Date(timeIntervalSince1970: 1_797_346_800)
            let readings = (0 ..< 11).map { minutes in
                PressureReading(
                    pressure: Measurement(value: 84.36, unit: .kilopascals),
                    timestamp: minute.addingTimeInterval(Double(minutes) * 60),
                    source: .barometer
                )
            }
            let (stream, barometer) = AsyncStream<PressureReading>.makeStream()
            for reading in readings {
                barometer.yield(reading)
            }
            barometer.finish()
            let expectedFirst = PressureReadingBatch(readings: Array(readings[0 ..< 10])).userInfo
            let expectedSecond = PressureReadingBatch(readings: [readings[10]]).userInfo

            let sut = Container.barometerRecorder()
            await sut.record(stream)

            verify(session).transferUserInfo(.value(expectedFirst)).called(.once)
            verify(session).transferUserInfo(.value(expectedSecond)).called(.once)
        }
    }

    // The screen starts a recording each time the app comes to the front, through the recorder it
    // resolves then, and the app can leave and come back within a minute.
    @Test func twoRecordingsInTheSameMinuteSendOneReadingOfIt() async throws {
        try await withTestContainer {
            Container.barometerRecorder.useProduction()
            let (transfers, transfer) = AsyncStream<[String: Data]>.makeStream()
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { userInfo in
                DeferredTask { transfer.yield(userInfo) }.eraseToAnyUnitOfWork()
            }
            Container.watchSession.register { session }
            let minute = Date(timeIntervalSince1970: 1_797_346_800)
            let readings = [10.0, 40, 70].map { seconds in
                PressureReading(
                    pressure: Measurement(value: 84.36, unit: .kilopascals),
                    timestamp: minute.addingTimeInterval(seconds),
                    source: .barometer
                )
            }
            let (first, firstBarometer) = AsyncStream<PressureReading>.makeStream()
            firstBarometer.yield(readings[0])
            firstBarometer.finish()
            let (second, secondBarometer) = AsyncStream<PressureReading>.makeStream()
            secondBarometer.yield(readings[1])
            secondBarometer.yield(readings[2])
            secondBarometer.finish()
            let expected = [PressureReadingBatch(readings: [readings[0]]), PressureReadingBatch(readings: [readings[2]])]

            await Container.barometerRecorder().record(first)
            let sut = Container.barometerRecorder()
            await sut.record(second)
            transfer.finish()
            var actual: [PressureReadingBatch] = []
            for await userInfo in transfers {
                actual.append(try PressureReadingBatch(userInfo: userInfo))
            }

            #expect(actual == expected)
        }
    }
}
