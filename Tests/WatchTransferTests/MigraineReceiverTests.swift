import Afluent
import DependencyInjection
import Foundation
import MigraineLog
import Mockable
import Testing
import WatchTransfer

// The iPhone's receiver against the real migraine log and identifiers, kept in memory, with the watch
// session mocked: each test yields what the watch sent into the session's stream and finishes it, so
// `run` returns once it has kept everything and sent every receipt.
@Suite(.timeLimit(.minutes(1)))
struct MigraineReceiverTests {
    @Test func aMigraineLoggedOnTheWatchReachesThePhonesLog() async throws {
        try await withTestContainer {
            Container.migraineReceiver.useProduction()
            Container.receivedMigraineIDs.useProduction()
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(id: UUID(), start: Date(timeIntervalSince1970: 1_700_000_000.5), end: nil, severity: .mild)
            let (deliveries, delivery) = AsyncStream<[String: Data]>.makeStream()
            delivery.yield(entry.userInfo)
            delivery.finish()
            let session = MockWatchSession()
            given(session).activate().willReturn()
            given(session).receivedUserInfo.willReturn(deliveries)
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let expected = [entry]

            let sut = Container.migraineReceiver()
            await sut.run()
            let actual = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

            #expect(actual == expected)
        }
    }

    @Test func runningActivatesTheSessionOnce() async {
        await withTestContainer {
            Container.migraineReceiver.useProduction()
            Container.receivedMigraineIDs.useProduction()
            Container.migraineLogStore.useProduction()
            let (deliveries, delivery) = AsyncStream<[String: Data]>.makeStream()
            delivery.finish()
            let session = MockWatchSession()
            given(session).activate().willReturn()
            given(session).receivedUserInfo.willReturn(deliveries)
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }

            let sut = Container.migraineReceiver()
            await sut.run()

            verify(session).activate().called(.once)
        }
    }

    @Test func theSameMigraineSentTwiceIsLoggedOnce() async throws {
        try await withTestContainer {
            Container.migraineReceiver.useProduction()
            Container.receivedMigraineIDs.useProduction()
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_700_000_000))
            let (deliveries, delivery) = AsyncStream<[String: Data]>.makeStream()
            delivery.yield(entry.userInfo)
            delivery.yield(entry.userInfo)
            delivery.finish()
            let session = MockWatchSession()
            given(session).activate().willReturn()
            given(session).receivedUserInfo.willReturn(deliveries)
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let expected = [entry]

            let sut = Container.migraineReceiver()
            await sut.run()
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
            let (deliveries, delivery) = AsyncStream<[String: Data]>.makeStream()
            delivery.yield(entry.userInfo)
            delivery.finish()
            let session = MockWatchSession()
            given(session).activate().willReturn()
            given(session).receivedUserInfo.willReturn(deliveries)
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let expected = [entry]

            let sut = Container.migraineReceiver()
            await sut.run()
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
            let (deliveries, delivery) = AsyncStream<[String: Data]>.makeStream()
            delivery.yield(entries[0].userInfo)
            delivery.yield(entries[1].userInfo)
            delivery.finish()
            let session = MockWatchSession()
            given(session).activate().willReturn()
            given(session).receivedUserInfo.willReturn(deliveries)
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let expected = Set(entries)

            let sut = Container.migraineReceiver()
            await sut.run()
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
            let (deliveries, delivery) = AsyncStream<[String: Data]>.makeStream()
            delivery.yield([:])
            delivery.yield(["id": Data([1, 2, 3])])
            delivery.yield(entry.userInfo)
            delivery.finish()
            let session = MockWatchSession()
            given(session).activate().willReturn()
            given(session).receivedUserInfo.willReturn(deliveries)
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let expected = [entry]

            let sut = Container.migraineReceiver()
            await sut.run()
            let actual = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

            #expect(actual == expected)
        }
    }

    @Test func aMigraineIsLookedUpAmongThoseThatStartedAtTheSameMoment() async {
        await withTestContainer {
            Container.migraineReceiver.useProduction()
            Container.receivedMigraineIDs.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_700_000_000.75))
            let (deliveries, delivery) = AsyncStream<[String: Data]>.makeStream()
            delivery.yield(entry.userInfo)
            delivery.finish()
            let session = MockWatchSession()
            given(session).activate().willReturn()
            given(session).receivedUserInfo.willReturn(deliveries)
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            let migraineLog = MockMigraineLogStore()
            given(migraineLog).entries(in: .any).willProduce { _ in DeferredTask { [] }.eraseToAnyUnitOfWork() }
            given(migraineLog).append(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            Container.migraineLogStore.register { migraineLog }
            let expected = DateInterval(start: entry.start, duration: 0)

            let sut = Container.migraineReceiver()
            await sut.run()

            verify(migraineLog).entries(in: .value(expected)).called(.once)
            verify(migraineLog).append(.value(entry)).called(.once)
        }
    }

    @Test func aMigraineTheLogCouldNotKeepDoesNotStopTheNextOne() async {
        await withTestContainer {
            Container.migraineReceiver.useProduction()
            Container.receivedMigraineIDs.useProduction()
            let entries = [MigraineEntry(start: Date(timeIntervalSince1970: 1)), MigraineEntry(start: Date(timeIntervalSince1970: 2))]
            let (deliveries, delivery) = AsyncStream<[String: Data]>.makeStream()
            delivery.yield(entries[0].userInfo)
            delivery.yield(entries[1].userInfo)
            delivery.finish()
            let session = MockWatchSession()
            given(session).activate().willReturn()
            given(session).receivedUserInfo.willReturn(deliveries)
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            let migraineLog = MockMigraineLogStore()
            given(migraineLog).entries(in: .any).willProduce { _ in DeferredTask { [] }.eraseToAnyUnitOfWork() }
            given(migraineLog).append(.any).willProduce { _ in DeferredTask { throw MigraineLogError.cannotSave }.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            Container.migraineLogStore.register { migraineLog }

            let sut = Container.migraineReceiver()
            await sut.run()

            verify(migraineLog).append(.value(entries[0])).called(.once)
            verify(migraineLog).append(.value(entries[1])).called(.once)
        }
    }

    @Test func aMigraineIsNotLoggedWhenTheLogCannotBeReadToLookForIt() async {
        await withTestContainer {
            Container.migraineReceiver.useProduction()
            Container.receivedMigraineIDs.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
            let (deliveries, delivery) = AsyncStream<[String: Data]>.makeStream()
            delivery.yield(entry.userInfo)
            delivery.finish()
            let session = MockWatchSession()
            given(session).activate().willReturn()
            given(session).receivedUserInfo.willReturn(deliveries)
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            let migraineLog = MockMigraineLogStore()
            given(migraineLog).entries(in: .any).willProduce { _ in DeferredTask { throw MigraineLogError.cannotFetch }.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            Container.migraineLogStore.register { migraineLog }

            let sut = Container.migraineReceiver()
            await sut.run()

            verify(migraineLog).append(.any).called(.never)
        }
    }

    @Test func aKeptMigraineIsAcknowledgedWithAReceiptOfItsIdentifier() async {
        await withTestContainer {
            Container.migraineReceiver.useProduction()
            Container.receivedMigraineIDs.useProduction()
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(id: UUID(), start: Date(timeIntervalSince1970: 1_700_000_000), end: nil, severity: .severe)
            let (deliveries, delivery) = AsyncStream<[String: Data]>.makeStream()
            delivery.yield(entry.userInfo)
            delivery.finish()
            let session = MockWatchSession()
            given(session).activate().willReturn()
            given(session).receivedUserInfo.willReturn(deliveries)
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let expected = MigraineReceipt(id: entry.id).userInfo

            let sut = Container.migraineReceiver()
            await sut.run()

            verify(session).transferUserInfo(.value(expected)).called(.once)
            verify(session).transferUserInfo(.any).called(.once)
        }
    }

    @Test func aMigraineTheLogCouldNotKeepGetsNoReceipt() async {
        await withTestContainer {
            Container.migraineReceiver.useProduction()
            Container.receivedMigraineIDs.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
            let (deliveries, delivery) = AsyncStream<[String: Data]>.makeStream()
            delivery.yield(entry.userInfo)
            delivery.finish()
            let session = MockWatchSession()
            given(session).activate().willReturn()
            given(session).receivedUserInfo.willReturn(deliveries)
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            let migraineLog = MockMigraineLogStore()
            given(migraineLog).entries(in: .any).willProduce { _ in DeferredTask { [] }.eraseToAnyUnitOfWork() }
            given(migraineLog).append(.any).willProduce { _ in DeferredTask { throw MigraineLogError.cannotSave }.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            Container.migraineLogStore.register { migraineLog }

            let sut = Container.migraineReceiver()
            await sut.run()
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
            let (deliveries, delivery) = AsyncStream<[String: Data]>.makeStream()
            delivery.yield(entry.userInfo)
            delivery.yield(entry.userInfo)
            delivery.finish()
            let session = MockWatchSession()
            given(session).activate().willReturn()
            given(session).receivedUserInfo.willReturn(deliveries)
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
            await sut.run()

            verify(migraineLog).append(.value(entry)).called(.exactly(2))
            verify(session).transferUserInfo(.value(expected)).called(.once)
        }
    }

    @Test func aMigraineWhoseIdentifierCouldNotBeKeptGetsNoReceipt() async {
        await withTestContainer {
            Container.migraineReceiver.useProduction()
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
            let (deliveries, delivery) = AsyncStream<[String: Data]>.makeStream()
            delivery.yield(entry.userInfo)
            delivery.finish()
            let session = MockWatchSession()
            given(session).activate().willReturn()
            given(session).receivedUserInfo.willReturn(deliveries)
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            let receivedIDs = MockReceivedMigraineIDs()
            given(receivedIDs).contains(.any).willProduce { _ in DeferredTask { false }.eraseToAnyUnitOfWork() }
            given(receivedIDs).insert(.any).willProduce { _ in
                DeferredTask { throw ReceivedMigraineIDsError.cannotSave }.eraseToAnyUnitOfWork()
            }
            Container.watchSession.register { session }
            Container.receivedMigraineIDs.register { receivedIDs }

            let sut = Container.migraineReceiver()
            await sut.run()

            verify(receivedIDs).insert(.value(entry.id)).called(.once)
            verify(session).transferUserInfo(.any).called(.never)
        }
    }

    @Test func aMigraineWhenTheIdentifiersCannotBeReadIsNeitherKeptNorAcknowledged() async {
        await withTestContainer {
            Container.migraineReceiver.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
            let (deliveries, delivery) = AsyncStream<[String: Data]>.makeStream()
            delivery.yield(entry.userInfo)
            delivery.finish()
            let session = MockWatchSession()
            given(session).activate().willReturn()
            given(session).receivedUserInfo.willReturn(deliveries)
            let receivedIDs = MockReceivedMigraineIDs()
            given(receivedIDs).contains(.any).willProduce { _ in
                DeferredTask { throw ReceivedMigraineIDsError.cannotRead }.eraseToAnyUnitOfWork()
            }
            let migraineLog = MockMigraineLogStore()
            Container.watchSession.register { session }
            Container.receivedMigraineIDs.register { receivedIDs }
            Container.migraineLogStore.register { migraineLog }

            let sut = Container.migraineReceiver()
            await sut.run()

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
            let (deliveries, delivery) = AsyncStream<[String: Data]>.makeStream()
            let (receipts, receipt) = AsyncStream<[String: Data]>.makeStream()
            let session = MockWatchSession()
            given(session).activate().willReturn()
            given(session).receivedUserInfo.willReturn(deliveries)
            given(session).transferUserInfo(.any).willProduce { userInfo in
                DeferredTask { receipt.yield(userInfo) }.eraseToAnyUnitOfWork()
            }
            Container.watchSession.register { session }
            let expectedReceipt = MigraineReceipt(id: entry.id).userInfo
            let expectedLog: [MigraineEntry] = []

            let sut = Container.migraineReceiver()
            let running = Task { await sut.run() }
            var sent = receipts.makeAsyncIterator()
            delivery.yield(entry.userInfo)
            let first = await sent.next()
            try await Container.migraineLogStore().remove(entry).execute()
            delivery.yield(entry.userInfo)
            let second = await sent.next()
            delivery.finish()
            await running.value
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
            let (deliveries, delivery) = AsyncStream<[String: Data]>.makeStream()
            delivery.yield(entry.userInfo)
            delivery.finish()
            let session = MockWatchSession()
            given(session).activate().willReturn()
            given(session).receivedUserInfo.willReturn(deliveries)
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            let migraineLog = MockMigraineLogStore()
            Container.watchSession.register { session }
            Container.migraineLogStore.register { migraineLog }
            try? await Container.receivedMigraineIDs().insert(entry.id).execute()
            let expected = MigraineReceipt(id: entry.id).userInfo

            let sut = Container.migraineReceiver()
            await sut.run()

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
            let (deliveries, delivery) = AsyncStream<[String: Data]>.makeStream()
            delivery.yield(entry.userInfo)
            delivery.finish()
            let session = MockWatchSession()
            given(session).activate().willReturn()
            given(session).receivedUserInfo.willReturn(deliveries)
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let expected = MigraineReceipt(id: entry.id).userInfo

            let sut = Container.migraineReceiver()
            await sut.run()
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
            let (deliveries, delivery) = AsyncStream<[String: Data]>.makeStream()
            delivery.yield(entries[0].userInfo)
            delivery.yield(entries[1].userInfo)
            delivery.finish()
            let session = MockWatchSession()
            given(session).activate().willReturn()
            given(session).receivedUserInfo.willReturn(deliveries)
            given(session).transferUserInfo(.any).willProduce { _ in
                DeferredTask { throw WatchSessionError.notActivated }.eraseToAnyUnitOfWork()
            }
            Container.watchSession.register { session }
            let expected = entries

            let sut = Container.migraineReceiver()
            await sut.run()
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
            let (deliveries, delivery) = AsyncStream<[String: Data]>.makeStream()
            delivery.yield(["id": Data([1, 2, 3])])
            delivery.finish()
            let session = MockWatchSession()
            given(session).activate().willReturn()
            given(session).receivedUserInfo.willReturn(deliveries)
            Container.watchSession.register { session }

            let sut = Container.migraineReceiver()
            await sut.run()

            verify(session).transferUserInfo(.any).called(.never)
        }
    }
}
