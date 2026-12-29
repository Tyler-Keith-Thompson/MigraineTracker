import Afluent
import AfluentTesting
import Clocks
import DependencyInjection
import Foundation
import MigraineLog
import Mockable
import Synchronization
import Testing
import WatchTransfer

// The watch's sender keeping a migraine the person logged by answering a question, against the real
// migraine log in memory, or a mocked one where a test makes it fail, with the session mocked.
@Suite(.timeLimit(.minutes(1)))
struct MigraineSenderKeepTests {
    @Test func aMigraineKeptIsInTheWatchsLogAndSentToThePhone() async throws {
        try await withTestContainer {
            Container.migraineSender.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.migraineLogStore.useProduction()
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            Container.migraineLogClock.register { MockWallClock() }
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_346_800), kind: .headache)
            let expectedLog = [entry]

            let sut = Container.migraineSender()
            try await sut.keep(entry).execute()
            let actualLog = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

            #expect(actualLog == expectedLog)
            verify(session).transferUserInfo(.value(entry.userInfo)).called(.once)
        }
    }

    // The same answer handed over twice names the same entry: kept once, sent each time, and kept
    // once on the iPhone (MigraineReceiver).
    @Test func aMigraineTheWatchsLogHoldsAlreadyIsSentAgainButNotKeptTwice() async throws {
        try await withTestContainer {
            Container.migraineSender.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.migraineLogStore.useProduction()
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            Container.migraineLogClock.register { MockWallClock() }
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_346_800))
            let expectedLog = [entry]

            let sut = Container.migraineSender()
            try await sut.keep(entry).execute()
            try await sut.keep(entry).execute()
            let actualLog = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

            #expect(actualLog == expectedLog)
            verify(session).transferUserInfo(.value(entry.userInfo)).called(2)
        }
    }

    @Test func anotherMigraineAtTheSameStartDoesntStopItBeingKept() async throws {
        try await withTestContainer {
            Container.migraineSender.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.migraineLogStore.useProduction()
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            Container.migraineLogClock.register { MockWallClock() }
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let start = Date(timeIntervalSince1970: 1_797_346_800)
            let other = MigraineEntry(start: start)
            let entry = MigraineEntry(start: start, kind: .headache)
            try await Container.migraineLogStore().append(other).execute()
            let expected: Set = [other, entry]

            let sut = Container.migraineSender()
            try await sut.keep(entry).execute()
            let actual = Set(try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute())

            #expect(actual == expected)
        }
    }

    @Test func aMigraineTheWatchsLogCouldntKeepIsNotSent() async {
        await withTestContainer {
            Container.migraineSender.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            Container.migraineLogClock.register { MockWallClock() }
            let migraineLog = MockMigraineLogStore()
            given(migraineLog).entries(in: .any).willProduce { _ in DeferredTask { [] }.eraseToAnyUnitOfWork() }
            given(migraineLog).append(.any).willProduce { _ in DeferredTask { throw MigraineLogError.cannotSave }.eraseToAnyUnitOfWork() }
            Container.migraineLogStore.register { migraineLog }
            let session = MockWatchSession()
            Container.watchSession.register { session }
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_346_800))

            let sut = Container.migraineSender()

            await #expect(throws: MigraineLogError.cannotSave) {
                try await sut.keep(entry).execute()
            }
            verify(session).transferUserInfo(.any).called(.never)
        }
    }

    // A failed send leaves it in the watch's log for the next launch, as a migraine logged with the
    // button is.
    @Test func aMigraineKeptThatCouldntBeSentStaysInTheWatchsLog() async throws {
        try await withTestContainer {
            Container.migraineSender.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.migraineLogStore.useProduction()
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            Container.migraineLogClock.register { MockWallClock() }
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask { throw WatchSessionError.notActivated }.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_346_800))
            let expectedLog = [entry]

            let sut = Container.migraineSender()
            try await sut.keep(entry).execute()
            let actualLog = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

            #expect(actualLog == expectedLog)
        }
    }

    // As with no iPhone paired, when the session never activates and a transfer waits for ever.
    @Test func aSessionThatDoesntTakeTheMigraineHoldsUpTheSaveForTwoSecondsAndGetsItAfter() async throws {
        try await withTestContainer {
            Container.migraineSender.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.migraineLogStore.useProduction()
            let clock = TestClock()
            Container.watchTransferClock.register { AnyClock(clock) }
            Container.migraineLogClock.register { MockWallClock() }
            let sending = SingleValueSubject<Void>()
            let active = SingleValueSubject<Void>()
            let sent = SingleValueSubject<Void>()
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in
                DeferredTask {
                    try? sending.send()
                    try await active.execute()
                    try sent.send()
                }
                .eraseToAnyUnitOfWork()
            }
            Container.watchSession.register { session }
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_346_800))
            let expectedLog = [entry]
            let finished = Mutex(false)

            let sut = Container.migraineSender()
            let keeping = Task {
                try await sut.keep(entry).execute()
                finished.withLock { $0 = true }
            }
            try await sending.execute()
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(10))
            await clock.advance(by: .milliseconds(1_999))
            let finishedEarly = finished.withLock { $0 }
            await clock.advance(by: .milliseconds(1))
            try await keeping.value
            let actualLog = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            try active.send()
            try await sent.execute()

            #expect(!finishedEarly)
            #expect(actualLog == expectedLog)
            verify(session).transferUserInfo(.value(entry.userInfo)).called(.once)
        }
    }
}
