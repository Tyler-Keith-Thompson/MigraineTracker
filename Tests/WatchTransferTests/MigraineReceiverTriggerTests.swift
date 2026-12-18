import Afluent
import DependencyInjection
import Foundation
import MigraineLog
import Mockable
import Testing
import WatchTransfer

// A migraine from the watch carries no triggers; what the person said on the iPhone came before it
// stays when the watch sends it again. Set up as MigraineReceiverTests: the real log and identifiers,
// kept in memory, with the watch session mocked.
@Suite(.timeLimit(.minutes(1)))
struct MigraineReceiverTriggerTests {
    @Test func aMigraineFromTheWatchArrivesWithNoTriggers() async throws {
        try await withTestContainer {
            Container.migraineReceiver.useProduction()
            Container.receivedMigraineIDs.useProduction()
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_700_000_000))
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let expected = [Triggers()]

            let sut = Container.migraineReceiver()
            await sut.receive(entry.userInfo)
            let actual = try await Container.migraineLogStore()
                .entries(in: DateInterval(start: .distantPast, end: .distantFuture))
                .execute()
                .map(\.triggers)

            #expect(actual == expected)
        }
    }

    @Test func triggersAddedOnThePhoneStayWhenTheWatchSendsTheMigraineAgain() async throws {
        try await withTestContainer {
            Container.migraineReceiver.useProduction()
            Container.receivedMigraineIDs.useProduction()
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_700_000_000))
            let triggers = Triggers([.stress, .poorSleep])
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let expected = [entry.replacingTriggers(with: triggers)]

            let sut = Container.migraineReceiver()
            await sut.receive(entry.userInfo)
            try await Container.migraineLogStore().updateTriggers(of: entry, to: triggers).execute()
            await sut.receive(entry.userInfo)
            let actual = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

            #expect(actual == expected)
        }
    }

    // The log holds it, tagged, though its identifier wasn't kept (the write after the append
    // failed): it is found in the log and left as it is.
    @Test func aTaggedMigraineTheLogHoldsKeepsItsTriggersWhenItArrives() async throws {
        try await withTestContainer {
            Container.migraineReceiver.useProduction()
            Container.receivedMigraineIDs.useProduction()
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_700_000_000))
            let triggers = Triggers([.alcohol], other: try TriggerName("Late night"))
            try await Container.migraineLogStore().append(entry).execute()
            try await Container.migraineLogStore().updateTriggers(of: entry, to: triggers).execute()
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let expected = [entry.replacingTriggers(with: triggers)]

            let sut = Container.migraineReceiver()
            await sut.receive(entry.userInfo)
            let actual = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

            #expect(actual == expected)
        }
    }
}
