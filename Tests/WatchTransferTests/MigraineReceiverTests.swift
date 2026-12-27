import Afluent
import Clocks
import DependencyInjection
import Foundation
import MigraineLog
import Mockable
import Synchronization
import Testing
import WatchTransfer

// The iPhone's receiver against the real migraine log and identifiers, kept in memory, with the watch
// session mocked: each test hands the receiver what the watch sent, one delivery at a time, as
// WatchInbox does, and each call returns once it has kept the migraine and sent its receipt.
@Suite(.timeLimit(.minutes(1)))
struct MigraineReceiverTests {
    @Test func aMigraineLoggedOnTheWatchReachesThePhonesLog() async throws {
        try await withTestContainer {
            Container.migraineReceiver.useProduction()
            Container.receivedMigraineIDs.useProduction()
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(id: UUID(), start: Date(timeIntervalSince1970: 1_700_000_000.5), end: nil, severity: .mild)
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let expected = [entry]

            let sut = Container.migraineReceiver()
            await sut.receive(entry.userInfo)
            let actual = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

            #expect(actual == expected)
        }
    }

    // The watch and the iPhone each in a container of its own, as each has a log of its own.
    @Test(arguments: [
        PainKind.migraine, .headache, .backPain, .jointPain(nil), .jointPain(.hands), .jointPain(.knees), .jointPain(.hips),
        .jointPain(.back), .jointPain(.other), .other(name: try PainName("Sinus pain"))
    ])
    func painOfAnyKindLoggedOnTheWatchReachesThePhonesLogWithItsKind(_ kind: PainKind) async throws {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let sent = Mutex<[[String: Data]]>([])
        let logged = await withTestContainer {
            Container.migraineSender.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.migraineLogStore.useProduction()
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(start)
            Container.migraineLogClock.register { wallClock }
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { userInfo in
                sent.withLock { $0.append(userInfo) }
                return DeferredTask {}.eraseToAnyUnitOfWork()
            }
            Container.watchSession.register { session }
            let sender = Container.migraineSender()
            let logged = await sender.next(after: sender.log(after: .ready, kind: kind))
            if case .logged(let entry) = logged {
                _ = await sender.next(after: .kept(entry))
            }
            return logged
        }
        let userInfo = try #require(sent.withLock { $0.first })
        try await withTestContainer {
            Container.migraineReceiver.useProduction()
            Container.receivedMigraineIDs.useProduction()
            Container.migraineLogStore.useProduction()
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }

            let sut = Container.migraineReceiver()
            await sut.receive(userInfo)
            let kept = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            let actual = try #require(kept.first)

            #expect(kept.count == 1)
            #expect(actual.kind == kind)
            #expect(actual.start == start)
            #expect(logged == .logged(actual))
        }
    }

    @Test func theSameMigraineSentTwiceIsLoggedOnce() async throws {
        try await withTestContainer {
            Container.migraineReceiver.useProduction()
            Container.receivedMigraineIDs.useProduction()
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_700_000_000))
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let expected = [entry]

            let sut = Container.migraineReceiver()
            await sut.receive(entry.userInfo)
            await sut.receive(entry.userInfo)
            let actual = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

            #expect(actual == expected)
        }
    }

    @Test func aMigraineTheLogAlreadyHoldsIsNotLoggedAgain() async throws {
        try await withTestContainer {
            Container.migraineReceiver.useProduction()
            Container.receivedMigraineIDs.useProduction()
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_700_000_000))
            try await Container.migraineLogStore().append(entry).execute()
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let expected = [entry]

            let sut = Container.migraineReceiver()
            await sut.receive(entry.userInfo)
            let actual = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

            #expect(actual == expected)
        }
    }

    @Test func twoMigrainesThatStartedAtTheSameMomentAreBothLogged() async throws {
        try await withTestContainer {
            Container.migraineReceiver.useProduction()
            Container.receivedMigraineIDs.useProduction()
            Container.migraineLogStore.useProduction()
            let start = Date(timeIntervalSince1970: 1_700_000_000)
            let entries = [MigraineEntry(start: start), MigraineEntry(start: start)]
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let expected = Set(entries)

            let sut = Container.migraineReceiver()
            await sut.receive(entries[0].userInfo)
            await sut.receive(entries[1].userInfo)
            let actual = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

            #expect(Set(actual) == expected)
            #expect(actual.count == expected.count)
        }
    }

    @Test func userInfoThatHoldsNoMigraineIsDroppedAndTheNextOneIsStillLogged() async throws {
        try await withTestContainer {
            Container.migraineReceiver.useProduction()
            Container.receivedMigraineIDs.useProduction()
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_700_000_000))
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let expected = [entry]

            let sut = Container.migraineReceiver()
            await sut.receive([:])
            await sut.receive(["id": Data([1, 2, 3])])
            await sut.receive(entry.userInfo)
            let actual = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

            #expect(actual == expected)
        }
    }

    @Test func aMigraineIsLookedUpAmongThoseThatStartedAtTheSameMoment() async {
        await withTestContainer {
            Container.migraineReceiver.useProduction()
            Container.receivedMigraineIDs.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_700_000_000.75))
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            let migraineLog = MockMigraineLogStore()
            given(migraineLog).entries(in: .any).willProduce { _ in DeferredTask { [] }.eraseToAnyUnitOfWork() }
            given(migraineLog).append(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            Container.migraineLogStore.register { migraineLog }
            let expected = DateInterval(start: entry.start, duration: 0)

            let sut = Container.migraineReceiver()
            await sut.receive(entry.userInfo)

            verify(migraineLog).entries(in: .value(expected)).called(.once)
            verify(migraineLog).append(.value(entry)).called(.once)
        }
    }

    @Test func aMigraineTheLogCouldNotKeepDoesNotStopTheNextOne() async {
        await withTestContainer {
            Container.migraineReceiver.useProduction()
            Container.receivedMigraineIDs.useProduction()
            let entries = [MigraineEntry(start: Date(timeIntervalSince1970: 1)), MigraineEntry(start: Date(timeIntervalSince1970: 2))]
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            let migraineLog = MockMigraineLogStore()
            given(migraineLog).entries(in: .any).willProduce { _ in DeferredTask { [] }.eraseToAnyUnitOfWork() }
            given(migraineLog).append(.any).willProduce { _ in DeferredTask { throw MigraineLogError.cannotSave }.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            Container.migraineLogStore.register { migraineLog }

            let sut = Container.migraineReceiver()
            await sut.receive(entries[0].userInfo)
            await sut.receive(entries[1].userInfo)

            verify(migraineLog).append(.value(entries[0])).called(.once)
            verify(migraineLog).append(.value(entries[1])).called(.once)
        }
    }

    @Test func aMigraineIsNotLoggedWhenTheLogCannotBeReadToLookForIt() async {
        await withTestContainer {
            Container.migraineReceiver.useProduction()
            Container.receivedMigraineIDs.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            let migraineLog = MockMigraineLogStore()
            given(migraineLog).entries(in: .any).willProduce { _ in DeferredTask { throw MigraineLogError.cannotFetch }.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            Container.migraineLogStore.register { migraineLog }

            let sut = Container.migraineReceiver()
            await sut.receive(entry.userInfo)

            verify(migraineLog).append(.any).called(.never)
        }
    }

    @Test func aKeptMigraineIsAcknowledgedWithAReceiptOfItsIdentifier() async {
        await withTestContainer {
            Container.migraineReceiver.useProduction()
            Container.receivedMigraineIDs.useProduction()
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(id: UUID(), start: Date(timeIntervalSince1970: 1_700_000_000), end: nil, severity: .severe)
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let expected = MigraineReceipt(id: entry.id).userInfo

            let sut = Container.migraineReceiver()
            await sut.receive(entry.userInfo)

            verify(session).transferUserInfo(.value(expected)).called(.once)
            verify(session).transferUserInfo(.any).called(.once)
        }
    }

    @Test func aMigraineTheLogCouldNotKeepGetsNoReceipt() async {
        await withTestContainer {
            Container.migraineReceiver.useProduction()
            Container.receivedMigraineIDs.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            let migraineLog = MockMigraineLogStore()
            given(migraineLog).entries(in: .any).willProduce { _ in DeferredTask { [] }.eraseToAnyUnitOfWork() }
            given(migraineLog).append(.any).willProduce { _ in DeferredTask { throw MigraineLogError.cannotSave }.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            Container.migraineLogStore.register { migraineLog }

            let sut = Container.migraineReceiver()
            await sut.receive(entry.userInfo)
            let actual = (try? await Container.receivedMigraineIDs().contains(entry.id).execute()) ?? true

            verify(session).transferUserInfo(.any).called(.never)
            #expect(!actual)
        }
    }

    @Test func aMigraineThatFailedToKeepIsKeptAndAcknowledgedWhenItArrivesAgain() async {
        await withTestContainer {
            Container.migraineReceiver.useProduction()
            Container.receivedMigraineIDs.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            let migraineLog = MockMigraineLogStore()
            given(migraineLog).entries(in: .any).willProduce { _ in DeferredTask { [] }.eraseToAnyUnitOfWork() }
            // The first append fails, and every one after it succeeds.
            let failedOnce = SingleValueSubject<Void>()
            given(migraineLog).append(.any).willProduce { _ in
                DeferredTask {
                    guard failedOnce.isCompleted else {
                        try? failedOnce.send()
                        throw MigraineLogError.cannotSave
                    }
                }.eraseToAnyUnitOfWork()
            }
            Container.watchSession.register { session }
            Container.migraineLogStore.register { migraineLog }
            let expected = MigraineReceipt(id: entry.id).userInfo

            let sut = Container.migraineReceiver()
            await sut.receive(entry.userInfo)
            await sut.receive(entry.userInfo)

            verify(migraineLog).append(.value(entry)).called(.exactly(2))
            verify(session).transferUserInfo(.value(expected)).called(.once)
        }
    }

    @Test func aMigraineWhoseIdentifierCouldNotBeKeptGetsNoReceipt() async {
        await withTestContainer {
            Container.migraineReceiver.useProduction()
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            let receivedIDs = MockReceivedMigraineIDs()
            given(receivedIDs).contains(.any).willProduce { _ in DeferredTask { false }.eraseToAnyUnitOfWork() }
            given(receivedIDs).insert(.any).willProduce { _ in
                DeferredTask { throw ReceivedMigraineIDsError.cannotSave }.eraseToAnyUnitOfWork()
            }
            Container.watchSession.register { session }
            Container.receivedMigraineIDs.register { receivedIDs }

            let sut = Container.migraineReceiver()
            await sut.receive(entry.userInfo)

            verify(receivedIDs).insert(.value(entry.id)).called(.once)
            verify(session).transferUserInfo(.any).called(.never)
        }
    }

    @Test func aMigraineWhenTheIdentifiersCannotBeReadIsNeitherKeptNorAcknowledged() async {
        await withTestContainer {
            Container.migraineReceiver.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
            let session = MockWatchSession()
            let receivedIDs = MockReceivedMigraineIDs()
            given(receivedIDs).contains(.any).willProduce { _ in
                DeferredTask { throw ReceivedMigraineIDsError.cannotRead }.eraseToAnyUnitOfWork()
            }
            let migraineLog = MockMigraineLogStore()
            Container.watchSession.register { session }
            Container.receivedMigraineIDs.register { receivedIDs }
            Container.migraineLogStore.register { migraineLog }

            let sut = Container.migraineReceiver()
            await sut.receive(entry.userInfo)

            verify(migraineLog).append(.any).called(.never)
            verify(session).transferUserInfo(.any).called(.never)
        }
    }

    @Test func aMigraineDeletedOnThePhoneIsNotKeptAgainWhenTheWatchSendsItAgainButIsAcknowledged() async throws {
        try await withTestContainer {
            Container.migraineReceiver.useProduction()
            Container.receivedMigraineIDs.useProduction()
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_700_000_000))
            let (receipts, receipt) = AsyncStream<[String: Data]>.makeStream()
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { userInfo in
                DeferredTask { receipt.yield(userInfo) }.eraseToAnyUnitOfWork()
            }
            Container.watchSession.register { session }
            let expectedReceipt = MigraineReceipt(id: entry.id).userInfo
            let expectedLog: [MigraineEntry] = []

            let sut = Container.migraineReceiver()
            var sent = receipts.makeAsyncIterator()
            await sut.receive(entry.userInfo)
            let first = await sent.next()
            try await Container.migraineLogStore().remove(entry).execute()
            await sut.receive(entry.userInfo)
            let second = await sent.next()
            let actualLog = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

            #expect(first == expectedReceipt)
            #expect(second == expectedReceipt)
            #expect(actualLog == expectedLog)
        }
    }

    @Test func aMigraineReceivedBeforeIsNotLookedForInTheLogOrKeptAgain() async {
        await withTestContainer {
            Container.migraineReceiver.useProduction()
            Container.receivedMigraineIDs.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            let migraineLog = MockMigraineLogStore()
            Container.watchSession.register { session }
            Container.migraineLogStore.register { migraineLog }
            try? await Container.receivedMigraineIDs().insert(entry.id).execute()
            let expected = MigraineReceipt(id: entry.id).userInfo

            let sut = Container.migraineReceiver()
            await sut.receive(entry.userInfo)

            verify(migraineLog).entries(in: .any).called(.never)
            verify(migraineLog).append(.any).called(.never)
            verify(session).transferUserInfo(.value(expected)).called(.once)
        }
    }

    @Test func aMigraineTheLogAlreadyHoldsHasItsIdentifierKeptAndIsAcknowledged() async throws {
        try await withTestContainer {
            Container.migraineReceiver.useProduction()
            Container.receivedMigraineIDs.useProduction()
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
            try await Container.migraineLogStore().append(entry).execute()
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let expected = MigraineReceipt(id: entry.id).userInfo

            let sut = Container.migraineReceiver()
            await sut.receive(entry.userInfo)
            let actual = try await Container.receivedMigraineIDs().contains(entry.id).execute()

            #expect(actual)
            verify(session).transferUserInfo(.value(expected)).called(.once)
        }
    }

    @Test func aReceiptThatCouldNotBeSentDoesNotStopTheNextMigraine() async throws {
        try await withTestContainer {
            Container.migraineReceiver.useProduction()
            Container.receivedMigraineIDs.useProduction()
            Container.migraineLogStore.useProduction()
            let entries = [MigraineEntry(start: Date(timeIntervalSince1970: 1)), MigraineEntry(start: Date(timeIntervalSince1970: 2))]
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in
                DeferredTask { throw WatchSessionError.notActivated }.eraseToAnyUnitOfWork()
            }
            Container.watchSession.register { session }
            let expected = entries

            let sut = Container.migraineReceiver()
            await sut.receive(entries[0].userInfo)
            await sut.receive(entries[1].userInfo)
            let actual = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

            #expect(actual == expected)
            verify(session).transferUserInfo(.any).called(.exactly(2))
        }
    }

    @Test func userInfoThatHoldsNoMigraineGetsNoReceipt() async {
        await withTestContainer {
            Container.migraineReceiver.useProduction()
            Container.receivedMigraineIDs.useProduction()
            Container.migraineLogStore.useProduction()
            let session = MockWatchSession()
            Container.watchSession.register { session }

            let sut = Container.migraineReceiver()
            await sut.receive(["id": Data([1, 2, 3])])

            verify(session).transferUserInfo(.any).called(.never)
        }
    }
}
