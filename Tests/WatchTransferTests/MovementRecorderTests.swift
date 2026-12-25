import Afluent
import BarometerService
import DependencyInjection
import Foundation
import MigraineLog
import Mockable
import Synchronization
import Testing
import WatchMovement
import WatchTransfer

// The watch's recorder with its sensor, bookmark, session, clock and the system's time to finish mocked,
// the bookmark over a value the test reads. `midnight` is 2026-12-16 00:00 UTC; the hours in the tests are
// counted from it, and an hour can be read from 3 minutes after its end, in 12 slices of 5 minutes.
@Suite(.timeLimit(.minutes(1)))
struct MovementRecorderTests {
    // At 03:03:00 hour 2 ended just 3 minutes ago, so hours 0, 1 and 2 go, oldest first, a transfer each.
    // Hour 1 has nothing recorded: nothing is sent for it, and it isn't read again. Each hour is read five
    // minutes at a time, each slice from where the last ended, and what they hold is added up: a sample of
    // 1.25 g in each, 250 mg over 12 seconds, alone in its minute and so still.
    @Test func eachFinishedHourIsSentOldestFirstAndOneWithNothingRecordedIsPassedOver() async {
        await withTestContainer {
            Container.movementRecorder.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let clock = MockWallClock()
            given(clock).now.willReturn(midnight.addingTimeInterval(3 * 3_600 + 180))
            Container.migraineLogClock.register { clock }
            let activity = MockExpiringActivity()
            given(activity).perform(reason: .any, .any).willReturn()
            Container.expiringActivity.register { activity }
            let kept = Mutex<Date?>(midnight)
            let bookmark = MockMovementBookmark()
            given(bookmark).hour.willProduce { kept.withLock { $0 } }
            given(bookmark).move(to: .any).willProduce { hour in kept.withLock { $0 = hour } }
            Container.movementBookmark.register { bookmark }
            let sensor = MockMovementSensor()
            given(sensor).isAvailable.willReturn(true)
            given(sensor).authorizationStatus.willReturn(.authorized)
            given(sensor).startRecording(for: .any).willReturn()
            func hour(_ index: Int) -> MovementHour {
                MovementHour(
                    start: midnight.addingTimeInterval(Double(index) * 3_600), recordedSeconds: 12, meanMovement: 250, stillMinutes: 12, isWorn: false
                )
            }
            let read = Mutex<[DateInterval]>([])
            given(sensor).movement(from: .any, to: .any, addedTo: .any).willProduce { start, end, accumulator in
                read.withLock { $0.append(DateInterval(start: start, end: end)) }
                var accumulator = accumulator
                if MovementHour.start(holding: start) != hour(1).start {
                    accumulator.add(x: 0, y: 0, z: 1.25, at: start.addingTimeInterval(1))
                }
                let movement = accumulator
                return DeferredTask { movement }.eraseToAnyUnitOfWork()
            }
            Container.movementSensor.register { sensor }
            let sent = Mutex<[[String: Data]]>([])
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { userInfo in
                DeferredTask { sent.withLock { $0.append(userInfo) } }.eraseToAnyUnitOfWork()
            }
            Container.watchSession.register { session }
            let expected = [hour(0), hour(2)].map { MovementHourBatch(hours: [$0]).userInfo }
            let expectedBookmark = midnight.addingTimeInterval(3 * 3_600)
            let expectedRead = (0 ..< 36).map { DateInterval(start: midnight.addingTimeInterval(Double($0) * 300), duration: 300) }

            let sut = Container.movementRecorder()
            await sut.run()
            let actual = sent.withLock { $0 }
            let actualBookmark = kept.withLock { $0 }

            #expect(actual == expected)
            #expect(actualBookmark == expectedBookmark)
            #expect(read.withLock { $0 } == expectedRead)
            verify(sensor).startRecording(for: .value(12 * 3_600)).called(.once)
        }
    }

    // A second short of 3 minutes past the hour: its last samples may not be there yet.
    @Test func anHourThatEndedUnderThreeMinutesAgoWaitsForTheNextCall() async {
        await withTestContainer {
            Container.movementRecorder.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let clock = MockWallClock()
            given(clock).now.willReturn(midnight.addingTimeInterval(3_600 + 179))
            Container.migraineLogClock.register { clock }
            let activity = MockExpiringActivity()
            given(activity).perform(reason: .any, .any).willReturn()
            Container.expiringActivity.register { activity }
            let bookmark = MockMovementBookmark()
            given(bookmark).hour.willReturn(midnight)
            Container.movementBookmark.register { bookmark }
            let sensor = MockMovementSensor()
            given(sensor).isAvailable.willReturn(true)
            given(sensor).authorizationStatus.willReturn(.authorized)
            given(sensor).startRecording(for: .any).willReturn()
            Container.movementSensor.register { sensor }
            Container.watchSession.register { MockWatchSession() }

            let sut = Container.movementRecorder()
            await sut.run()

            verify(sensor).startRecording(for: .any).called(.once)
            verify(sensor).movement(from: .any, to: .any, addedTo: .any).called(.never)
            verify(bookmark).move(to: .any).called(.never)
        }
    }

    // The first launch, at 10:20: the recording starts and nothing is read, and the hour it started in is
    // the first to be sent. A bookmark past that hour was kept before the clock was set back, and is moved
    // back to it.
    @Test(arguments: [nil, 11.0])
    func withoutABookmarkThatCanBeRightTheHoursStartWithTheOneNowFallsIn(keptHour: Double?) async {
        await withTestContainer {
            Container.movementRecorder.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let clock = MockWallClock()
            given(clock).now.willReturn(midnight.addingTimeInterval(10 * 3_600 + 20 * 60))
            Container.migraineLogClock.register { clock }
            let activity = MockExpiringActivity()
            given(activity).perform(reason: .any, .any).willReturn()
            Container.expiringActivity.register { activity }
            let bookmark = MockMovementBookmark()
            given(bookmark).hour.willReturn(keptHour.map { midnight.addingTimeInterval($0 * 3_600) })
            given(bookmark).move(to: .any).willReturn()
            Container.movementBookmark.register { bookmark }
            let sensor = MockMovementSensor()
            given(sensor).isAvailable.willReturn(true)
            given(sensor).authorizationStatus.willReturn(.notDetermined)
            given(sensor).startRecording(for: .any).willReturn()
            Container.movementSensor.register { sensor }
            Container.watchSession.register { MockWatchSession() }
            let expected = midnight.addingTimeInterval(10 * 3_600)

            let sut = Container.movementRecorder()
            await sut.run()

            verify(sensor).startRecording(for: .value(12 * 3_600)).called(.once)
            verify(sensor).movement(from: .any, to: .any, addedTo: .any).called(.never)
            verify(bookmark).move(to: .any).called(.once)
            verify(bookmark).move(to: .value(expected)).called(.once)
        }
    }

    // Ten days since the last call. At 00:20 three days back is 00:20 too, so the first whole hour still
    // kept is 01:00. At 01:00 the hour that began just three days back counts, so it is the same one. Its
    // transfer fails, which ends the call before the 70 after it.
    @Test(arguments: [(20.0 * 60, 1.0), (3_600, 1)])
    func hoursOlderThanThreeDaysArePassedOverUnread(secondsPastMidnight: Double, firstHour: Double) async {
        await withTestContainer {
            Container.movementRecorder.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let clock = MockWallClock()
            given(clock).now.willReturn(midnight.addingTimeInterval(secondsPastMidnight))
            Container.migraineLogClock.register { clock }
            let activity = MockExpiringActivity()
            given(activity).perform(reason: .any, .any).willReturn()
            Container.expiringActivity.register { activity }
            let bookmark = MockMovementBookmark()
            given(bookmark).hour.willReturn(midnight.addingTimeInterval(-10 * 24 * 3_600))
            Container.movementBookmark.register { bookmark }
            let read = Mutex<[Date]>([])
            let sensor = MockMovementSensor()
            given(sensor).isAvailable.willReturn(true)
            given(sensor).authorizationStatus.willReturn(.authorized)
            given(sensor).startRecording(for: .any).willReturn()
            given(sensor).movement(from: .any, to: .any, addedTo: .any).willProduce { start, _, accumulator in
                if start == accumulator.start { read.withLock { $0.append(start) } }
                var accumulator = accumulator
                accumulator.add(x: 0, y: 0, z: 1.25, at: start.addingTimeInterval(1))
                let movement = accumulator
                return DeferredTask { movement }.eraseToAnyUnitOfWork()
            }
            Container.movementSensor.register { sensor }
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in
                DeferredTask { throw WatchSessionError.notActivated }.eraseToAnyUnitOfWork()
            }
            Container.watchSession.register { session }
            let expected = [midnight.addingTimeInterval((-72 + firstHour) * 3_600)]

            let sut = Container.movementRecorder()
            await sut.run()
            let actual = read.withLock { $0 }

            #expect(actual == expected)
        }
    }

    // Hour 0 goes, hour 1's transfer fails, and hour 2 isn't read: the next call starts from hour 1, which
    // it sends as it was read the first time.
    @Test func aTransferThatFailsEndsTheCallAndTheNextOneStartsFromItsHour() async {
        await withTestContainer {
            Container.movementRecorder.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let clock = MockWallClock()
            given(clock).now.willReturn(midnight.addingTimeInterval(4 * 3_600))
            Container.migraineLogClock.register { clock }
            let activity = MockExpiringActivity()
            given(activity).perform(reason: .any, .any).willReturn()
            Container.expiringActivity.register { activity }
            let kept = Mutex<Date?>(midnight)
            let bookmark = MockMovementBookmark()
            given(bookmark).hour.willProduce { kept.withLock { $0 } }
            given(bookmark).move(to: .any).willProduce { hour in kept.withLock { $0 = hour } }
            Container.movementBookmark.register { bookmark }
            let read = Mutex<[Date]>([])
            let sensor = MockMovementSensor()
            given(sensor).isAvailable.willReturn(true)
            given(sensor).authorizationStatus.willReturn(.authorized)
            given(sensor).startRecording(for: .any).willReturn()
            given(sensor).movement(from: .any, to: .any, addedTo: .any).willProduce { start, _, accumulator in
                if start == accumulator.start { read.withLock { $0.append(start) } }
                var accumulator = accumulator
                accumulator.add(x: 0, y: 0, z: 1.25, at: start.addingTimeInterval(1))
                let movement = accumulator
                return DeferredTask { movement }.eraseToAnyUnitOfWork()
            }
            Container.movementSensor.register { sensor }
            let transfers = Mutex<[[String: Data]]>([])
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { userInfo in
                DeferredTask {
                    let transfer = transfers.withLock { transfers in
                        transfers.append(userInfo)
                        return transfers.count
                    }
                    if transfer == 2 { throw WatchSessionError.notActivated }
                }.eraseToAnyUnitOfWork()
            }
            Container.watchSession.register { session }
            let hours = (0 ..< 3).map { midnight.addingTimeInterval(Double($0) * 3_600) }
            let expectedTransfers = [0, 1, 1, 2].map { index in
                MovementHourBatch(hours: [
                    MovementHour(start: hours[index], recordedSeconds: 12, meanMovement: 250, stillMinutes: 12, isWorn: false)
                ]).userInfo
            }

            let sut = Container.movementRecorder()
            await sut.run()
            let bookmarkAfterFailure = kept.withLock { $0 }
            await sut.run()
            let actual = read.withLock { $0 }
            let actualBookmark = kept.withLock { $0 }

            #expect(bookmarkAfterFailure == hours[1])
            #expect(actual == hours)
            #expect(transfers.withLock { $0 } == expectedTransfers)
            #expect(actualBookmark == midnight.addingTimeInterval(3 * 3_600))
        }
    }

    // Cancelled while hour 0's third slice is read, or its last: no other slice is read then, nor again once
    // the slice is done, and the next call reads the rest alone and sends the hour whole, once. An hour that
    // held nothing is passed over the same way.
    @Test(arguments: [(3, true), (12, true), (3, false), (12, false)])
    func aCallCancelledWhileItReadsLeavesTheNextOneOnlyTheSlicesLeft(slice: Int, isRecorded: Bool) async {
        await withTestContainer {
            Container.movementRecorder.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let clock = MockWallClock()
            given(clock).now.willReturn(midnight.addingTimeInterval(3_600 + 180))
            Container.migraineLogClock.register { clock }
            let activity = MockExpiringActivity()
            given(activity).perform(reason: .any, .any).willReturn()
            Container.expiringActivity.register { activity }
            let kept = Mutex<Date?>(midnight)
            let bookmark = MockMovementBookmark()
            given(bookmark).hour.willProduce { kept.withLock { $0 } }
            given(bookmark).move(to: .any).willProduce { hour in kept.withLock { $0 = hour } }
            Container.movementBookmark.register { bookmark }
            let reading = SingleValueSubject<Void>()
            let samples = SingleValueSubject<Void>()
            let read = Mutex<[Date]>([])
            let sensor = MockMovementSensor()
            given(sensor).isAvailable.willReturn(true)
            given(sensor).authorizationStatus.willReturn(.authorized)
            given(sensor).startRecording(for: .any).willReturn()
            // The real read isn't stopped by a cancellation, so this one waits in a task of its own.
            given(sensor).movement(from: .any, to: .any, addedTo: .any).willProduce { start, _, accumulator in
                let count = read.withLock { read in
                    read.append(start)
                    return read.count
                }
                var accumulator = accumulator
                if isRecorded { accumulator.add(x: 0, y: 0, z: 1.25, at: start.addingTimeInterval(1)) }
                let movement = accumulator
                return DeferredTask {
                    if count == slice {
                        try? reading.send()
                        await Task { try? await samples.execute() }.value
                    }
                    return movement
                }.eraseToAnyUnitOfWork()
            }
            Container.movementSensor.register { sensor }
            let sent = Mutex<[[String: Data]]>([])
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { userInfo in
                DeferredTask { sent.withLock { $0.append(userInfo) } }.eraseToAnyUnitOfWork()
            }
            Container.watchSession.register { session }
            let hour = MovementHour(start: midnight, recordedSeconds: 12, meanMovement: 250, stillMinutes: 12, isWorn: false)
            let expected = isRecorded ? [MovementHourBatch(hours: [hour]).userInfo] : []
            let expectedRead = (0 ..< 12).map { midnight.addingTimeInterval(Double($0) * 300) }

            let sut = Container.movementRecorder()
            let call = Task { await sut.run() }
            try? await reading.execute()
            call.cancel()
            try? samples.send()
            await call.value
            let readByTheFirst = read.withLock { $0.count }
            await sut.run()

            #expect(readByTheFirst == slice)
            #expect(read.withLock { $0 } == expectedRead)
            #expect(sent.withLock { $0 } == expected)
            #expect(kept.withLock { $0 } == midnight.addingTimeInterval(3_600))
        }
    }

    // The system gives time as the pass starts and says it has run out while the second slice is read: the
    // pass ends there, as a cancelled one does, though no one cancelled the call.
    @Test func aPassWhoseTimeRunsOutEndsAfterTheSliceItReads() async {
        await withTestContainer {
            Container.movementRecorder.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let clock = MockWallClock()
            given(clock).now.willReturn(midnight.addingTimeInterval(3_600 + 180))
            Container.migraineLogClock.register { clock }
            let block = Mutex<(@Sendable (Bool) -> Void)?>(nil)
            let activity = MockExpiringActivity()
            given(activity).perform(reason: .any, .any).willProduce { _, given in block.withLock { $0 = given } }
            Container.expiringActivity.register { activity }
            let bookmark = MockMovementBookmark()
            given(bookmark).hour.willReturn(midnight)
            Container.movementBookmark.register { bookmark }
            let read = Mutex(0)
            let sensor = MockMovementSensor()
            given(sensor).isAvailable.willReturn(true)
            given(sensor).authorizationStatus.willReturn(.authorized)
            given(sensor).startRecording(for: .any).willReturn()
            given(sensor).movement(from: .any, to: .any, addedTo: .any).willProduce { _, _, accumulator in
                DeferredTask {
                    let count = read.withLock { count in
                        count += 1
                        return count
                    }
                    if count == 2 { block.withLock { $0 }?(true) }
                    return accumulator
                }.eraseToAnyUnitOfWork()
            }
            Container.movementSensor.register { sensor }
            let session = MockWatchSession()
            Container.watchSession.register { session }

            let sut = Container.movementRecorder()
            await sut.run()

            verify(sensor).movement(from: .any, to: .any, addedTo: .any).called(.exactly(2))
            verify(session).transferUserInfo(.any).called(.never)
            verify(bookmark).move(to: .any).called(.never)
        }
    }

    // The system's time ends when its block returns, so the block, called on a thread of its own as the
    // system does, returns only once the hour was sent.
    @Test func theSystemsTimeIsHeldUntilThePassEnds() async {
        await withTestContainer {
            Container.movementRecorder.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let clock = MockWallClock()
            given(clock).now.willReturn(midnight.addingTimeInterval(3_600 + 180))
            Container.migraineLogClock.register { clock }
            let events = Mutex<[String]>([])
            let returned = SingleValueSubject<Void>()
            let activity = MockExpiringActivity()
            given(activity).perform(reason: .any, .any).willProduce { _, block in
                Thread.detachNewThread {
                    block(false)
                    events.withLock { $0.append("returned") }
                    try? returned.send()
                }
            }
            Container.expiringActivity.register { activity }
            let bookmark = MockMovementBookmark()
            given(bookmark).hour.willReturn(midnight)
            given(bookmark).move(to: .any).willReturn()
            Container.movementBookmark.register { bookmark }
            let sensor = MockMovementSensor()
            given(sensor).isAvailable.willReturn(true)
            given(sensor).authorizationStatus.willReturn(.authorized)
            given(sensor).startRecording(for: .any).willReturn()
            given(sensor).movement(from: .any, to: .any, addedTo: .any).willProduce { start, _, accumulator in
                var accumulator = accumulator
                accumulator.add(x: 0, y: 0, z: 1.25, at: start.addingTimeInterval(1))
                let movement = accumulator
                return DeferredTask {
                    // Room for a block that waits for nothing to return first.
                    for _ in 0 ..< 1_000 { await Task.yield() }
                    return movement
                }.eraseToAnyUnitOfWork()
            }
            Container.movementSensor.register { sensor }
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in
                DeferredTask { events.withLock { $0.append("sent") } }.eraseToAnyUnitOfWork()
            }
            Container.watchSession.register { session }

            let sut = Container.movementRecorder()
            await sut.run()
            try? await returned.execute()

            #expect(events.withLock { $0 } == ["sent", "returned"])
        }
    }

    // A second call is made and cancelled while the first reads hour 0, so its own pass never runs: the
    // recording was extended all the same.
    @Test func aCallCancelledWhileItWaitsHasStillStartedTheRecording() async {
        await withTestContainer {
            Container.movementRecorder.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let clock = MockWallClock()
            given(clock).now.willReturn(midnight.addingTimeInterval(3_600 + 180))
            Container.migraineLogClock.register { clock }
            let activity = MockExpiringActivity()
            given(activity).perform(reason: .any, .any).willReturn()
            Container.expiringActivity.register { activity }
            let bookmark = MockMovementBookmark()
            given(bookmark).hour.willReturn(midnight)
            given(bookmark).move(to: .any).willReturn()
            Container.movementBookmark.register { bookmark }
            let reading = SingleValueSubject<Void>()
            let samples = SingleValueSubject<Void>()
            let sensor = MockMovementSensor()
            given(sensor).isAvailable.willReturn(true)
            given(sensor).authorizationStatus.willReturn(.authorized)
            given(sensor).startRecording(for: .any).willReturn()
            given(sensor).movement(from: .any, to: .any, addedTo: .any).willProduce { start, _, accumulator in
                DeferredTask {
                    if start == midnight {
                        try? reading.send()
                        try? await samples.execute()
                    }
                    return accumulator
                }.eraseToAnyUnitOfWork()
            }
            Container.movementSensor.register { sensor }
            Container.watchSession.register { MockWatchSession() }

            let sut = Container.movementRecorder()
            let first = Task { await sut.run() }
            try? await reading.execute()
            let second = Task { await sut.run() }
            second.cancel()
            try? samples.send()
            await first.value
            await second.value

            verify(sensor).startRecording(for: .value(12 * 3_600)).called(.exactly(2))
            verify(bookmark).move(to: .any).called(.once)
        }
    }

    // Twenty more calls are made while the first reads hour 0's first slice, which ends only once each of
    // them has started its recording, the last step before its pass is queued, and has had a thousand turns
    // to start a read of its own. None does: at most one read is under way at any moment, and the hour is
    // read and sent once.
    @Test func callsAtOnceRunOneAfterTheOther() async {
        await withTestContainer {
            Container.movementRecorder.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let clock = MockWallClock()
            given(clock).now.willReturn(midnight.addingTimeInterval(3_600 + 180))
            Container.migraineLogClock.register { clock }
            let activity = MockExpiringActivity()
            given(activity).perform(reason: .any, .any).willReturn()
            Container.expiringActivity.register { activity }
            let kept = Mutex<Date?>(midnight)
            let bookmark = MockMovementBookmark()
            given(bookmark).hour.willProduce { kept.withLock { $0 } }
            given(bookmark).move(to: .any).willProduce { hour in kept.withLock { $0 = hour } }
            Container.movementBookmark.register { bookmark }
            let reading = SingleValueSubject<Void>()
            let samples = SingleValueSubject<Void>()
            let reads = Mutex((underWay: 0, peak: 0))
            let (starts, start) = AsyncStream<Void>.makeStream()
            let sensor = MockMovementSensor()
            given(sensor).isAvailable.willReturn(true)
            given(sensor).authorizationStatus.willReturn(.authorized)
            given(sensor).startRecording(for: .any).willProduce { _ in _ = start.yield() }
            given(sensor).movement(from: .any, to: .any, addedTo: .any).willProduce { sliceStart, _, accumulator in
                var accumulator = accumulator
                accumulator.add(x: 0, y: 0, z: 1.25, at: sliceStart.addingTimeInterval(1))
                let movement = accumulator
                return DeferredTask {
                    reads.withLock { $0 = ($0.underWay + 1, max($0.peak, $0.underWay + 1)) }
                    if sliceStart == midnight {
                        try? reading.send()
                        try? await samples.execute()
                        for _ in 0 ..< 1_000 { await Task.yield() }
                    }
                    reads.withLock { $0.underWay -= 1 }
                    return movement
                }.eraseToAnyUnitOfWork()
            }
            Container.movementSensor.register { sensor }
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }

            let sut = Container.movementRecorder()
            let first = Task { await sut.run() }
            try? await reading.execute()
            let others = (0 ..< 20).map { _ in Task { await sut.run() } }
            for await _ in starts.prefix(1 + others.count) {}
            try? samples.send()
            await first.value
            for other in others {
                await other.value
            }

            #expect(reads.withLock { $0.peak } == 1)
            verify(sensor).startRecording(for: .any).called(.exactly(21))
            verify(sensor).movement(from: .any, to: .any, addedTo: .any).called(.exactly(12))
            verify(session).transferUserInfo(.any).called(.once)
        }
    }

    @Test(arguments: [(false, MotionAuthorizationStatus.authorized), (true, .denied), (true, .restricted)])
    func aDeviceThatCantRecordOrARefusedAccessDoesNothing(isAvailable: Bool, status: MotionAuthorizationStatus) async {
        await withTestContainer {
            Container.movementRecorder.useProduction()
            Container.migraineLogClock.register { MockWallClock() }
            let activity = MockExpiringActivity()
            given(activity).perform(reason: .any, .any).willReturn()
            Container.expiringActivity.register { activity }
            let bookmark = MockMovementBookmark()
            Container.movementBookmark.register { bookmark }
            let sensor = MockMovementSensor()
            given(sensor).isAvailable.willReturn(isAvailable)
            given(sensor).authorizationStatus.willReturn(status)
            Container.movementSensor.register { sensor }
            let session = MockWatchSession()
            Container.watchSession.register { session }

            let sut = Container.movementRecorder()
            await sut.run()

            verify(sensor).startRecording(for: .any).called(.never)
            verify(sensor).movement(from: .any, to: .any, addedTo: .any).called(.never)
            verify(session).transferUserInfo(.any).called(.never)
            verify(bookmark).move(to: .any).called(.never)
        }
    }
}
