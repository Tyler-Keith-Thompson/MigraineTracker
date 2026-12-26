import Afluent
import AfluentTesting
import Clocks
import DependencyInjection
import Foundation
import MigraineLog
import Mockable
import PressureUnits
import Testing
import WatchTransfer

// The watch's sender against the real migraine log, kept in memory, with the watch session and the
// clocks mocked. Undo's wait is gated on the test clock: each test waits until the sender sleeps on
// it before advancing it.
@Suite(.timeLimit(.minutes(1)))
struct MigraineSenderTests {
    @Test func aTapLogsAMigraineStartingNow() {
        withTestContainer {
            Container.migraineSender.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.migraineLogStore.useProduction()
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            let now = Date(timeIntervalSince1970: 1_700_000_000)
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now)
            Container.migraineLogClock.register { wallClock }
            Container.watchSession.register { MockWatchSession() }

            let sut = Container.migraineSender()
            let actual = sut.log(after: .ready, kind: .migraine)

            guard case .saving(let entry) = actual else {
                Issue.record("Expected a migraine being saved, got \(actual)")
                return
            }
            #expect(entry.start == now)
            #expect(entry.end == nil)
            #expect(entry.severity == nil)
        }
    }

    @Test func aTapLogsTheKindTheButtonLogs() {
        withTestContainer {
            Container.migraineSender.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.migraineLogStore.useProduction()
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(Date(timeIntervalSince1970: 1_700_000_000))
            Container.migraineLogClock.register { wallClock }
            Container.watchSession.register { MockWatchSession() }
            let expected = PainKind.jointPain(.knees)

            let sut = Container.migraineSender()
            let state = sut.log(after: .ready, kind: .jointPain(.knees))

            guard case .saving(let entry) = state else {
                Issue.record("Expected an entry being saved, got \(state)")
                return
            }
            let actual = entry.kind
            #expect(actual == expected)
        }
    }

    @Test(arguments: [
        WatchLogState.saving(MigraineEntry(start: Date(timeIntervalSince1970: 1))),
        .removing(MigraineEntry(start: Date(timeIntervalSince1970: 1)))
    ])
    func aTapWhileAMigraineIsBeingSavedOrRemovedDoesNothing(_ state: WatchLogState) {
        withTestContainer {
            Container.migraineSender.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.migraineLogStore.useProduction()
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            Container.migraineLogClock.register { MockWallClock() }
            Container.watchSession.register { MockWatchSession() }
            let expected = state

            let sut = Container.migraineSender()
            let actual = sut.log(after: state, kind: .migraine)

            #expect(actual == expected)
        }
    }

    @Test func aSavedMigraineIsLoggedOnTheWatchAndNotSent() async throws {
        try await withTestContainer {
            Container.migraineSender.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            Container.migraineLogClock.register { MockWallClock() }
            Container.migraineLogStore.useProduction()
            let session = MockWatchSession()
            Container.watchSession.register { session }
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_700_000_000))
            let expectedState = WatchLogState.logged(entry)
            let expectedLog = [entry]

            let sut = Container.migraineSender()
            let actual = await sut.next(after: .saving(entry))
            let actualLog = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

            #expect(actual == expectedState)
            #expect(actualLog == expectedLog)
            verify(session).transferUserInfo(.any).called(.never)
        }
    }

    @Test func aMigraineTheWatchCouldNotSaveFails() async {
        await withTestContainer {
            Container.migraineSender.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            Container.migraineLogClock.register { MockWallClock() }
            let migraineLog = MockMigraineLogStore()
            given(migraineLog).append(.any).willProduce { _ in DeferredTask { throw MigraineLogError.cannotSave }.eraseToAnyUnitOfWork() }
            Container.migraineLogStore.register { migraineLog }
            Container.watchSession.register { MockWatchSession() }
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
            let expected = WatchLogState.failed(entry)

            let sut = Container.migraineSender()
            let actual = await sut.next(after: .saving(entry))

            #expect(actual == expected)
        }
    }

    @Test func undoTimeIsTenSeconds() {
        let expected = Duration.seconds(10)

        let actual = WatchLogState.undoTime

        #expect(actual == expected)
    }

    @Test func aLoggedMigraineIsKeptOnceExactlyTenSecondsHavePassed() async throws {
        try await withTestContainer {
            Container.migraineSender.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineLogClock.register { MockWallClock() }
            let clock = TestClock()
            Container.watchTransferClock.register { AnyClock(clock) }
            let session = MockWatchSession()
            Container.watchSession.register { session }
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
            let expected = WatchLogState.kept(entry)

            let sut = Container.migraineSender()
            let waiting = Task { await sut.next(after: .logged(entry)) }
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(5))
            await clock.advance(by: .seconds(10))
            let actual = await waiting.value

            #expect(actual == expected)
            verify(session).transferUserInfo(.any).called(.never)
        }
    }

    @Test func aLoggedMigraineIsStillUndoableAMillisecondBeforeTenSeconds() async throws {
        try await withTestContainer {
            Container.migraineSender.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineLogClock.register { MockWallClock() }
            let clock = TestClock()
            Container.watchTransferClock.register { AnyClock(clock) }
            Container.watchSession.register { MockWatchSession() }
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))

            let sut = Container.migraineSender()
            let waiting = Task { await sut.next(after: .logged(entry)) }
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(5))
            await clock.advance(by: .milliseconds(9_999))
            let stillWaiting = (try? await clock.checkSuspension()) == nil
            waiting.cancel()
            let actual = await waiting.value

            #expect(stillWaiting)
            #expect(actual == nil)
        }
    }

    @Test func undoWithinTenSecondsKeepsTheMigraineOffThePhone() async throws {
        try await withTestContainer {
            Container.migraineSender.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.migraineLogStore.useProduction()
            let clock = TestClock()
            Container.watchTransferClock.register { AnyClock(clock) }
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(Date(timeIntervalSince1970: 1_700_000_000))
            Container.migraineLogClock.register { wallClock }
            let session = MockWatchSession()
            Container.watchSession.register { session }
            let expectedLog: [MigraineEntry] = []

            let sut = Container.migraineSender()
            let saving = sut.log(after: .ready, kind: .migraine)
            let logged = await sut.next(after: saving)
            guard let logged, let entry = logged.undoable else {
                Issue.record("Expected a logged migraine, got \(String(describing: logged))")
                return
            }
            let waiting = Task { await sut.next(after: logged) }
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(5))
            await clock.advance(by: .seconds(9))
            // Undo: the screen moves to the removal, which cancels the wait.
            waiting.cancel()
            let afterWait = await waiting.value
            let actual = await sut.next(after: .removing(entry))
            await clock.advance(by: .seconds(60))
            let actualLog = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

            #expect(afterWait == nil)
            #expect(actual == .removed(entry))
            #expect(actualLog == expectedLog)
            verify(session).transferUserInfo(.any).called(.never)
        }
    }

    @Test func aKeptMigraineIsSentToThePhone() async {
        await withTestContainer {
            Container.migraineSender.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.migraineLogStore.useProduction()
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            Container.migraineLogClock.register { MockWallClock() }
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let entry = MigraineEntry(id: UUID(), start: Date(timeIntervalSince1970: 1), end: Date(timeIntervalSince1970: 2), severity: .severe)

            let sut = Container.migraineSender()
            let actual = await sut.next(after: .kept(entry))

            #expect(actual == nil)
            verify(session).transferUserInfo(.value(entry.userInfo)).called(.once)
        }
    }

    @Test func aKeptMigraineThatCouldNotBeSentStaysInTheWatchsLog() async throws {
        try await withTestContainer {
            Container.migraineSender.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            Container.migraineLogClock.register { MockWallClock() }
            Container.migraineLogStore.useProduction()
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in
                DeferredTask { throw WatchSessionError.notActivated }.eraseToAnyUnitOfWork()
            }
            Container.watchSession.register { session }
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
            try await Container.migraineLogStore().append(entry).execute()
            let expectedLog = [entry]

            let sut = Container.migraineSender()
            let actual = await sut.next(after: .kept(entry))
            let actualLog = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

            #expect(actual == nil)
            #expect(actualLog == expectedLog)
        }
    }

    @Test func aSecondTapWhileUndoShowsSendsTheFirstMigraine() async throws {
        try await withTestContainer {
            Container.migraineSender.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.migraineLogStore.useProduction()
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(Date(timeIntervalSince1970: 20))
            Container.migraineLogClock.register { wallClock }
            let sent = SingleValueSubject<[String: Data]>()
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { userInfo in
                DeferredTask { try? sent.send(userInfo) }.eraseToAnyUnitOfWork()
            }
            Container.watchSession.register { session }
            let first = MigraineEntry(start: Date(timeIntervalSince1970: 10))
            let expected = first.userInfo

            let sut = Container.migraineSender()
            let actualState = sut.log(after: .logged(first), kind: .migraine)
            let actual = try await sent.execute()

            #expect(actual == expected)
            #expect(actualState.undoable == nil)
            verify(session).transferUserInfo(.any).called(.once)
        }
    }

    @Test func undoRemovesTheMigraineFromTheWatchsLog() async throws {
        try await withTestContainer {
            Container.migraineSender.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            Container.migraineLogClock.register { MockWallClock() }
            Container.migraineLogStore.useProduction()
            Container.watchSession.register { MockWatchSession() }
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
            try await Container.migraineLogStore().append(entry).execute()
            let expected = WatchLogState.removed(entry)
            let expectedLog: [MigraineEntry] = []

            let sut = Container.migraineSender()
            let actual = await sut.next(after: .removing(entry))
            let actualLog = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

            #expect(actual == expected)
            #expect(actualLog == expectedLog)
        }
    }

    @Test func undoOfAMigraineTheWatchsLogNoLongerHoldsCountsAsRemoved() async {
        await withTestContainer {
            Container.migraineSender.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            Container.migraineLogClock.register { MockWallClock() }
            Container.migraineLogStore.useProduction()
            Container.watchSession.register { MockWatchSession() }
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
            let expected = WatchLogState.removed(entry)

            let sut = Container.migraineSender()
            let actual = await sut.next(after: .removing(entry))

            #expect(actual == expected)
        }
    }

    @Test func undoThatCouldNotRemoveTheMigraineSaysSo() async {
        await withTestContainer {
            Container.migraineSender.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            Container.migraineLogClock.register { MockWallClock() }
            let migraineLog = MockMigraineLogStore()
            given(migraineLog).remove(.any).willProduce { _ in DeferredTask { throw MigraineLogError.cannotSave }.eraseToAnyUnitOfWork() }
            Container.migraineLogStore.register { migraineLog }
            Container.watchSession.register { MockWatchSession() }
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
            let expected = WatchLogState.notRemoved(entry)

            let sut = Container.migraineSender()
            let actual = await sut.next(after: .removing(entry))

            #expect(actual == expected)
        }
    }

    @Test(arguments: [
        WatchLogState.ready,
        .removed(MigraineEntry(start: Date(timeIntervalSince1970: 1))),
        .notRemoved(MigraineEntry(start: Date(timeIntervalSince1970: 1))),
        .failed(MigraineEntry(start: Date(timeIntervalSince1970: 1)))
    ])
    func statesWithNoWorkEndInNone(_ state: WatchLogState) async {
        await withTestContainer {
            Container.migraineSender.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            Container.migraineLogClock.register { MockWallClock() }
            let session = MockWatchSession()
            Container.watchSession.register { session }
            Container.migraineLogStore.register { MockMigraineLogStore() }

            let sut = Container.migraineSender()
            let actual = await sut.next(after: state)

            #expect(actual == nil)
            verify(session).transferUserInfo(.any).called(.never)
        }
    }

    @Test func runningActivatesTheSessionAndSendsEveryMigraineLoggedBeforeLaunch() async throws {
        try await withTestContainer {
            Container.migraineSender.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            Container.migraineLogStore.useProduction()
            let launch = Date(timeIntervalSince1970: 1_000)
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(launch)
            Container.migraineLogClock.register { wallClock }
            let before = [MigraineEntry(start: Date(timeIntervalSince1970: 10)), MigraineEntry(start: Date(timeIntervalSince1970: 999.5))]
            let atLaunch = MigraineEntry(start: launch)
            for entry in before + [atLaunch] {
                try await Container.migraineLogStore().append(entry).execute()
            }
            let (receipts, receipt) = AsyncStream<[String: Data]>.makeStream()
            receipt.finish()
            let (failures, failure) = AsyncStream<[String: Data]>.makeStream()
            failure.finish()
            let session = MockWatchSession()
            given(session).activate().willReturn()
            given(session).receivedUserInfo.willReturn(receipts)
            given(session).failedUserInfo.willReturn(failures)
            given(session).outstandingUserInfo().willProduce { DeferredTask { [] }.eraseToAnyUnitOfWork() }
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }

            let sut = Container.migraineSender()
            await sut.run()

            verify(session).activate().called(.once)
            verify(session).transferUserInfo(.value(before[0].userInfo)).called(.once)
            verify(session).transferUserInfo(.value(before[1].userInfo)).called(.once)
            verify(session).transferUserInfo(.value(atLaunch.userInfo)).called(.never)
        }
    }

    @Test func aMigraineWhoseTransferIsStillOutstandingIsNotSentAgainAtLaunch() async throws {
        try await withTestContainer {
            Container.migraineSender.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            Container.migraineLogStore.useProduction()
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(Date(timeIntervalSince1970: 1_000))
            Container.migraineLogClock.register { wallClock }
            let outstanding = MigraineEntry(start: Date(timeIntervalSince1970: 10))
            let unsent = MigraineEntry(start: Date(timeIntervalSince1970: 20))
            try await Container.migraineLogStore().append(outstanding).execute()
            try await Container.migraineLogStore().append(unsent).execute()
            let (receipts, receipt) = AsyncStream<[String: Data]>.makeStream()
            receipt.finish()
            let (failures, failure) = AsyncStream<[String: Data]>.makeStream()
            failure.finish()
            let session = MockWatchSession()
            given(session).activate().willReturn()
            given(session).receivedUserInfo.willReturn(receipts)
            given(session).failedUserInfo.willReturn(failures)
            // Something that holds no migraine among them is passed over.
            given(session).outstandingUserInfo().willProduce { DeferredTask { [[:], outstanding.userInfo] }.eraseToAnyUnitOfWork() }
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }

            let sut = Container.migraineSender()
            await sut.run()

            verify(session).transferUserInfo(.value(outstanding.userInfo)).called(.never)
            verify(session).transferUserInfo(.value(unsent.userInfo)).called(.once)
        }
    }

    @Test func everyMigraineIsSentAtLaunchWhenTheOutstandingTransfersCannotBeRead() async throws {
        try await withTestContainer {
            Container.migraineSender.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            Container.migraineLogStore.useProduction()
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(Date(timeIntervalSince1970: 1_000))
            Container.migraineLogClock.register { wallClock }
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 10))
            try await Container.migraineLogStore().append(entry).execute()
            let (receipts, receipt) = AsyncStream<[String: Data]>.makeStream()
            receipt.finish()
            let (failures, failure) = AsyncStream<[String: Data]>.makeStream()
            failure.finish()
            let session = MockWatchSession()
            given(session).activate().willReturn()
            given(session).receivedUserInfo.willReturn(receipts)
            given(session).failedUserInfo.willReturn(failures)
            given(session).outstandingUserInfo().willProduce {
                DeferredTask { throw WatchSessionError.notActivated }.eraseToAnyUnitOfWork()
            }
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }

            let sut = Container.migraineSender()
            await sut.run()

            verify(session).transferUserInfo(.value(entry.userInfo)).called(.once)
        }
    }

    @Test func aMigraineThePhonesReceiptNamesIsRemovedFromTheWatchsLog() async throws {
        try await withTestContainer {
            Container.migraineSender.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            Container.migraineLogStore.useProduction()
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(Date(timeIntervalSince1970: 0))
            Container.migraineLogClock.register { wallClock }
            let kept = MigraineEntry(start: Date(timeIntervalSince1970: 100))
            let waiting = MigraineEntry(start: Date(timeIntervalSince1970: 200))
            try await Container.migraineLogStore().append(kept).execute()
            try await Container.migraineLogStore().append(waiting).execute()
            let (receipts, receipt) = AsyncStream<[String: Data]>.makeStream()
            receipt.yield(MigraineReceipt(id: kept.id).userInfo)
            // Received twice, one for a migraine the watch doesn't hold, a migraine rather than a
            // receipt, and something that holds neither: none stops the next.
            receipt.yield(MigraineReceipt(id: kept.id).userInfo)
            receipt.yield(MigraineReceipt(id: UUID()).userInfo)
            receipt.yield(waiting.userInfo)
            receipt.yield([:])
            receipt.finish()
            let (failures, failure) = AsyncStream<[String: Data]>.makeStream()
            failure.finish()
            let session = MockWatchSession()
            given(session).activate().willReturn()
            given(session).receivedUserInfo.willReturn(receipts)
            given(session).failedUserInfo.willReturn(failures)
            given(session).outstandingUserInfo().willProduce { DeferredTask { [] }.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let expected = [waiting]

            let sut = Container.migraineSender()
            await sut.run()
            let actual = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

            #expect(actual == expected)
        }
    }

    // WatchConnectivity calls a transfer finished before the iPhone has kept it, so a transfer that
    // went through is no reason to remove anything: only a receipt is.
    @Test func aMigraineSentWithoutAReceiptBackStaysInTheWatchsLog() async throws {
        try await withTestContainer {
            Container.migraineSender.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            Container.migraineLogStore.useProduction()
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(Date(timeIntervalSince1970: 1_000))
            Container.migraineLogClock.register { wallClock }
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 100))
            try await Container.migraineLogStore().append(entry).execute()
            let (receipts, receipt) = AsyncStream<[String: Data]>.makeStream()
            receipt.finish()
            let (failures, failure) = AsyncStream<[String: Data]>.makeStream()
            failure.finish()
            let session = MockWatchSession()
            given(session).activate().willReturn()
            given(session).receivedUserInfo.willReturn(receipts)
            given(session).failedUserInfo.willReturn(failures)
            given(session).outstandingUserInfo().willProduce { DeferredTask { [] }.eraseToAnyUnitOfWork() }
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let expected = [entry]

            let sut = Container.migraineSender()
            await sut.run()
            let actual = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

            verify(session).transferUserInfo(.value(entry.userInfo)).called(.once)
            #expect(actual == expected)
        }
    }

    @Test func receiptsAreStillReadWhenTheWatchsLogCannotBeReadAtLaunch() async {
        await withTestContainer {
            Container.migraineSender.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            let launch = Date(timeIntervalSince1970: 1_000)
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(launch)
            Container.migraineLogClock.register { wallClock }
            let kept = MigraineEntry(start: Date(timeIntervalSince1970: 100))
            let migraineLog = MockMigraineLogStore()
            // What to send can't be read at launch; the whole log, read for a receipt, can.
            given(migraineLog).entries(in: .value(DateInterval(start: .distantPast, end: launch))).willProduce { _ in
                DeferredTask { throw MigraineLogError.cannotFetch }.eraseToAnyUnitOfWork()
            }
            given(migraineLog).entries(in: .value(DateInterval(start: .distantPast, end: .distantFuture))).willProduce { _ in
                DeferredTask { [kept] }.eraseToAnyUnitOfWork()
            }
            given(migraineLog).remove(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.migraineLogStore.register { migraineLog }
            let (receipts, receipt) = AsyncStream<[String: Data]>.makeStream()
            receipt.yield(MigraineReceipt(id: kept.id).userInfo)
            receipt.finish()
            let (failures, failure) = AsyncStream<[String: Data]>.makeStream()
            failure.finish()
            let session = MockWatchSession()
            given(session).activate().willReturn()
            given(session).receivedUserInfo.willReturn(receipts)
            given(session).failedUserInfo.willReturn(failures)
            given(session).outstandingUserInfo().willProduce { DeferredTask { [] }.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }

            let sut = Container.migraineSender()
            await sut.run()

            verify(migraineLog).remove(.value(kept)).called(.once)
            verify(session).transferUserInfo(.any).called(.never)
        }
    }

    @Test func aFailedTransferIsSentAgainThirtySecondsLaterAndNotBefore() async throws {
        try await withTestContainer {
            Container.migraineSender.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.migraineLogStore.useProduction()
            let clock = TestClock()
            Container.watchTransferClock.register { AnyClock(clock) }
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(Date(timeIntervalSince1970: 0))
            Container.migraineLogClock.register { wallClock }
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 100))
            let (receipts, receipt) = AsyncStream<[String: Data]>.makeStream()
            receipt.finish()
            let (failures, failure) = AsyncStream<[String: Data]>.makeStream()
            failure.yield(entry.userInfo)
            failure.finish()
            let session = MockWatchSession()
            given(session).activate().willReturn()
            given(session).receivedUserInfo.willReturn(receipts)
            given(session).failedUserInfo.willReturn(failures)
            given(session).outstandingUserInfo().willProduce { DeferredTask { [] }.eraseToAnyUnitOfWork() }
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }

            let sut = Container.migraineSender()
            let running = Task { await sut.run() }
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(5))
            await clock.advance(by: .milliseconds(29_999))
            let stillWaiting = (try? await clock.checkSuspension()) == nil
            verify(session).transferUserInfo(.any).called(.never)
            await clock.advance(by: .milliseconds(1))
            await running.value

            #expect(stillWaiting)
            verify(session).transferUserInfo(.value(entry.userInfo)).called(.once)
        }
    }

    @Test func eachFailureOfTheSameTransferWaitsTwiceAsLong() async throws {
        try await withTestContainer {
            Container.migraineSender.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.migraineLogStore.useProduction()
            let clock = TestClock()
            Container.watchTransferClock.register { AnyClock(clock) }
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(Date(timeIntervalSince1970: 0))
            Container.migraineLogClock.register { wallClock }
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 100))
            let (receipts, receipt) = AsyncStream<[String: Data]>.makeStream()
            receipt.finish()
            let (failures, failure) = AsyncStream<[String: Data]>.makeStream()
            let (sends, sent) = AsyncStream<Void>.makeStream()
            let session = MockWatchSession()
            given(session).activate().willReturn()
            given(session).receivedUserInfo.willReturn(receipts)
            given(session).failedUserInfo.willReturn(failures)
            given(session).outstandingUserInfo().willProduce { DeferredTask { [] }.eraseToAnyUnitOfWork() }
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask { sent.yield() }.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }

            let sut = Container.migraineSender()
            let running = Task { await sut.run() }
            var resends = sends.makeAsyncIterator()
            failure.yield(entry.userInfo)
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(5))
            await clock.advance(by: .seconds(30))
            await resends.next()
            failure.yield(entry.userInfo)
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(5))
            await clock.advance(by: .milliseconds(59_999))
            let stillWaiting = (try? await clock.checkSuspension()) == nil
            await clock.advance(by: .milliseconds(1))
            await resends.next()
            failure.finish()
            await running.value

            #expect(stillWaiting)
            verify(session).transferUserInfo(.value(entry.userInfo)).called(.exactly(2))
        }
    }

    @Test func aTransferIsSentAgainFiveTimesALaunchAtMost() async throws {
        try await withTestContainer {
            Container.migraineSender.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.migraineLogStore.useProduction()
            let clock = TestClock()
            Container.watchTransferClock.register { AnyClock(clock) }
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(Date(timeIntervalSince1970: 0))
            Container.migraineLogClock.register { wallClock }
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 100))
            let other = MigraineEntry(start: Date(timeIntervalSince1970: 200))
            let (receipts, receipt) = AsyncStream<[String: Data]>.makeStream()
            receipt.finish()
            let (failures, failure) = AsyncStream<[String: Data]>.makeStream()
            let (sends, sent) = AsyncStream<Void>.makeStream()
            let session = MockWatchSession()
            given(session).activate().willReturn()
            given(session).receivedUserInfo.willReturn(receipts)
            given(session).failedUserInfo.willReturn(failures)
            given(session).outstandingUserInfo().willProduce { DeferredTask { [] }.eraseToAnyUnitOfWork() }
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask { sent.yield() }.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }

            let sut = Container.migraineSender()
            let running = Task { await sut.run() }
            var resends = sends.makeAsyncIterator()
            for _ in 0 ..< 5 {
                failure.yield(entry.userInfo)
                try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(5))
                await clock.advance(by: .seconds(600))
                await resends.next()
            }
            // The sixth failure is left for the next launch; another migraine's first still goes.
            failure.yield(entry.userInfo)
            failure.yield(other.userInfo)
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(5))
            await clock.advance(by: .seconds(600))
            await resends.next()
            failure.finish()
            await running.value

            verify(session).transferUserInfo(.value(entry.userInfo)).called(.exactly(5))
            verify(session).transferUserInfo(.value(other.userInfo)).called(.once)
        }
    }

    @Test func aTapJustAfterUndosTimeRanOutSendsTheKeptMigraine() async throws {
        try await withTestContainer {
            Container.migraineSender.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.migraineLogStore.useProduction()
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(Date(timeIntervalSince1970: 20))
            Container.migraineLogClock.register { wallClock }
            let sent = SingleValueSubject<[String: Data]>()
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { userInfo in
                DeferredTask { try? sent.send(userInfo) }.eraseToAnyUnitOfWork()
            }
            Container.watchSession.register { session }
            let kept = MigraineEntry(start: Date(timeIntervalSince1970: 10))
            let expected = kept.userInfo

            let sut = Container.migraineSender()
            let actualState = sut.log(after: .kept(kept), kind: .migraine)
            let actual = try await sent.execute()

            #expect(actual == expected)
            #expect(actualState.undoable == nil)
            verify(session).transferUserInfo(.any).called(.once)
        }
    }

    @Test func aSaveRunsToTheEndWhenTheScreenStopsWaitingForIt() async throws {
        try await withTestContainer {
            Container.migraineSender.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            Container.migraineLogClock.register { MockWallClock() }
            Container.watchSession.register { MockWatchSession() }
            let started = SingleValueSubject<Void>()
            let gate = SingleValueSubject<Void>()
            let migraineLog = MockMigraineLogStore()
            given(migraineLog).append(.any).willProduce { _ in
                DeferredTask {
                    try? started.send()
                    try await gate.execute()
                }.eraseToAnyUnitOfWork()
            }
            Container.migraineLogStore.register { migraineLog }
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
            let expected = WatchLogState.logged(entry)

            let sut = Container.migraineSender()
            let saving = Task { await sut.next(after: .saving(entry)) }
            try await started.execute()
            saving.cancel()
            try gate.send()
            let actual = await saving.value

            #expect(actual == expected)
            verify(migraineLog).append(.value(entry)).called(.once)
        }
    }

    @Test func aRemovalRunsToTheEndWhenTheScreenStopsWaitingForIt() async throws {
        try await withTestContainer {
            Container.migraineSender.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            Container.migraineLogClock.register { MockWallClock() }
            Container.watchSession.register { MockWatchSession() }
            let started = SingleValueSubject<Void>()
            let gate = SingleValueSubject<Void>()
            let migraineLog = MockMigraineLogStore()
            given(migraineLog).remove(.any).willProduce { _ in
                DeferredTask {
                    try? started.send()
                    try await gate.execute()
                }.eraseToAnyUnitOfWork()
            }
            Container.migraineLogStore.register { migraineLog }
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
            let expected = WatchLogState.removed(entry)

            let sut = Container.migraineSender()
            let removing = Task { await sut.next(after: .removing(entry)) }
            try await started.execute()
            removing.cancel()
            try gate.send()
            let actual = await removing.value

            #expect(actual == expected)
            verify(migraineLog).remove(.value(entry)).called(.once)
        }
    }

    // The system hands the app what the iPhone sent for the watch face among the receipts.
    @Test func aReportForTheWatchFaceGoesToTheReportReceiver() async throws {
        await withTestContainer {
            Container.migraineSender.useProduction()
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            Container.migraineLogStore.useProduction()
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(Date(timeIntervalSince1970: 1_000))
            Container.migraineLogClock.register { wallClock }
            let report = PressureReport(
                pressure: Measurement(value: 1_018, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_346_800),
                threeHourChange: nil,
                unit: .hectopascals
            )
            let (deliveries, delivery) = AsyncStream<[String: Data]>.makeStream()
            delivery.yield(report.applicationContext)
            delivery.yield(MigraineReceipt(id: UUID()).userInfo)
            delivery.finish()
            let session = MockWatchSession()
            given(session).activate().willReturn()
            given(session).receivedUserInfo.willReturn(deliveries)
            given(session).failedUserInfo.willProduce { AsyncStream { $0.finish() } }
            given(session).outstandingUserInfo().willProduce { DeferredTask { [] }.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let receiver = MockPressureReportReceiver()
            given(receiver).receive(.any).willReturn()
            Container.pressureReportReceiver.register { receiver }

            let sut = Container.migraineSender()
            await sut.run()

            verify(receiver).receive(.value(report.applicationContext)).called(.once)
            verify(receiver).receive(.any).called(.once)
        }
    }
}
