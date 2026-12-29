import Afluent
import DependencyInjection
import Foundation
import MigraineLog
import Mockable
import Testing
import WatchTransfer

// The keeper over the real record of what was logged lately, with the reload mocked. The store is the real
// one in memory, or a mock where a test makes it fail. waitUntilNewestKept() says when the keeper has caught
// up, so no test waits on time. Now is 2026-12-15T15:00Z, 1_797_346_800.
@Suite(.timeLimit(.minutes(1)))
struct RecentLogKeeperTests {
    @Test func eachChangeIsKeptAndTheWidgetsDrawnAgain() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_346_800)
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now)
            Container.migraineLogClock.register { wallClock }
            Container.recentEntries.useProduction()
            Container.recentLogStore.useProduction()
            let timelines = MockTimelineReloader()
            given(timelines).reloadAllTimelines().willReturn()
            Container.watchTransferTimelineReloader.register { timelines }
            Container.recentLogKeeper.useProduction()
            let entry = MigraineEntry(start: now, kind: .headache)
            let expectedLogged = RecentLog(entries: [entry])
            let expectedUndone = RecentLog()

            let sut = Container.recentLogKeeper()
            let running = Task { await sut.run() }
            await sut.waitUntilNewestKept()
            verify(timelines).reloadAllTimelines().called(.never)
            Container.recentEntries().update(with: .logged(entry), at: now)
            await sut.waitUntilNewestKept()
            let actualLogged = try await Container.recentLogStore().newest().execute()
            Container.recentEntries().update(with: .removed(entry), at: now)
            await sut.waitUntilNewestKept()
            let actualUndone = try await Container.recentLogStore().newest().execute()
            running.cancel()
            await running.value

            #expect(actualLogged == expectedLogged)
            #expect(actualUndone == expectedUndone)
            verify(timelines).reloadAllTimelines().called(2)
        }
    }

    @Test func whatTheLastLaunchKeptIsTakenInBeforeAnythingIsKept() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_346_800)
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now)
            Container.migraineLogClock.register { wallClock }
            Container.recentEntries.useProduction()
            Container.recentLogStore.useProduction()
            let timelines = MockTimelineReloader()
            given(timelines).reloadAllTimelines().willReturn()
            Container.watchTransferTimelineReloader.register { timelines }
            Container.recentLogKeeper.useProduction()
            let earlier = MigraineEntry(start: now.addingTimeInterval(-600), kind: .migraine)
            let entry = MigraineEntry(start: now, kind: .headache)
            try await Container.recentLogStore().keep(RecentLog(entries: [earlier])).execute()
            let expected = RecentLog(entries: [earlier, entry])

            let sut = Container.recentLogKeeper()
            let running = Task { await sut.run() }
            await sut.waitUntilNewestKept()
            let repeated = Container.recentEntries().newestRepeat(of: .migraine, at: now)
            Container.recentEntries().update(with: .logged(entry), at: now)
            await sut.waitUntilNewestKept()
            let actual = try await Container.recentLogStore().newest().execute()
            running.cancel()
            await running.value

            #expect(repeated == earlier)
            #expect(actual == expected)
        }
    }

    // As before the watch's first unlock: what the last launch kept may be there, so nothing is written over
    // it until something is logged.
    @Test func aRecordThatCantBeReadIsNotWrittenOverUntilSomethingIsLogged() async throws {
        await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_346_800)
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now)
            Container.migraineLogClock.register { wallClock }
            Container.recentEntries.useProduction()
            let store = MockRecentLogStore()
            given(store)
                .newest().willProduce { DeferredTask { throw RecentLogStoreError.cannotRead }.eraseToAnyUnitOfWork() }
                .keep(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.recentLogStore.register { store }
            let timelines = MockTimelineReloader()
            given(timelines).reloadAllTimelines().willReturn()
            Container.watchTransferTimelineReloader.register { timelines }
            Container.recentLogKeeper.useProduction()
            let entry = MigraineEntry(start: now, kind: .headache)

            let sut = Container.recentLogKeeper()
            let running = Task { await sut.run() }
            await sut.waitUntilNewestKept()
            verify(store).keep(.any).called(.never)
            Container.recentEntries().update(with: .logged(entry), at: now)
            await sut.waitUntilNewestKept()
            running.cancel()
            await running.value

            verify(store).keep(.value(RecentLog(entries: [entry]))).called(.once)
        }
    }

    @Test func aChangeThatCantBeKeptAsksNoReloadAndTheNextIsKept() async throws {
        await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_346_800)
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now)
            Container.migraineLogClock.register { wallClock }
            Container.recentEntries.useProduction()
            let entry = MigraineEntry(start: now, kind: .headache)
            let next = MigraineEntry(start: now, kind: .migraine)
            let store = MockRecentLogStore()
            given(store)
                .newest().willProduce { DeferredTask { RecentLog() }.eraseToAnyUnitOfWork() }
                .keep(.value(RecentLog(entries: [entry]))).willProduce { _ in
                    DeferredTask { throw RecentLogStoreError.cannotSave }.eraseToAnyUnitOfWork()
                }
                .keep(.value(RecentLog(entries: [entry, next]))).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.recentLogStore.register { store }
            let timelines = MockTimelineReloader()
            given(timelines).reloadAllTimelines().willReturn()
            Container.watchTransferTimelineReloader.register { timelines }
            Container.recentLogKeeper.useProduction()

            let sut = Container.recentLogKeeper()
            let running = Task { await sut.run() }
            Container.recentEntries().update(with: .logged(entry), at: now)
            await sut.waitUntilNewestKept()
            verify(timelines).reloadAllTimelines().called(.never)
            Container.recentEntries().update(with: .logged(next), at: now)
            await sut.waitUntilNewestKept()
            running.cancel()
            await running.value

            verify(timelines).reloadAllTimelines().called(.once)
        }
    }

    // The app runs the keeper it resolves at launch, and the button's intent waits on the one it resolves.
    // Were they two, the wait would never end.
    @Test func whatWaitsResolvesTheKeeperTheAppRuns() async {
        await withTestContainer {
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(Date(timeIntervalSince1970: 1_797_346_800))
            Container.migraineLogClock.register { wallClock }
            Container.recentEntries.useProduction()
            Container.recentLogStore.useProduction()
            Container.watchTransferTimelineReloader.register { MockTimelineReloader() }
            Container.recentLogKeeper.useProduction()

            let running = Task { await Container.recentLogKeeper().run() }
            await Container.recentLogKeeper().waitUntilNewestKept()
            running.cancel()

            await running.value
        }
    }

    @Test func aWaitForTheNewestEndsWhenItIsCancelled() async {
        await withTestContainer {
            Container.migraineLogClock.register { MockWallClock() }
            Container.recentEntries.useProduction()
            Container.recentLogStore.useProduction()
            Container.watchTransferTimelineReloader.register { MockTimelineReloader() }
            Container.recentLogKeeper.useProduction()

            let sut = Container.recentLogKeeper()
            // The keeper never runs, so nothing is ever kept.
            let waiting = Task { await sut.waitUntilNewestKept() }
            waiting.cancel()

            await waiting.value
        }
    }
}
