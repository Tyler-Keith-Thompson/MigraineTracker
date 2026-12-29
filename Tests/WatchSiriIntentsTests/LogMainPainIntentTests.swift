#if canImport(AppIntents)
import Afluent
import AfluentTesting
import AppIntents
import Clocks
import DependencyInjection
import Foundation
import IntentSupport
import MigraineLog
import Mockable
import Synchronization
import Testing
import WatchTransfer
@testable import WatchSiriIntents

// The intent the Smart Stack's log button runs, performed as the system performs it, over the real sender,
// record of recent entries, its keeper and queue, and a mocked watch session. What the button shows next is
// what the recent log store holds once the intent returns. Now is 2026-12-16 15:44 UTC, 1_797_435_840.
@Suite(.timeLimit(.minutes(1)))
struct LogMainPainIntentTests {
    @Test func itRunsInTheBackgroundOnAnUnlockedWatchAndSiriDoesntOfferIt() {
        #expect(LogMainPainIntent.supportedModes == .background)
        #expect(LogMainPainIntent.authenticationPolicy == .requiresAuthentication)
        #expect(!LogMainPainIntent.isDiscoverable)
    }

    // The watch and the iPhone each in a container of its own, as each has a log of its own. The session
    // delivers the migraine twice, as it can when the watch sends it again at its next launch.
    @Test func aTapLogsTheMainKindNowAndItReachesThePhonesLogOnce() async throws {
        let now = Date(timeIntervalSince1970: 1_797_435_840)
        let sent = Mutex<[[String: Data]]>([])
        let logged = try await withTestContainer {
            Container.intentGate.useProduction()
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now)
            Container.migraineLogClock.register { wallClock }
            Container.pressureReportStore.useProduction()
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            Container.pressureReportReceiver.useProduction()
            Container.migraineSender.useProduction()
            Container.recentEntries.useProduction()
            Container.recentLogStore.useProduction()
            Container.recentLogKeeper.useProduction()
            Container.siriLogQueue.useProduction()
            Container.watchSiriIntentsClock.register { AnyClock(TestClock()) }
            Container.painLogger.useProduction()
            let timelines = MockTimelineReloader()
            given(timelines).reloadAllTimelines().willReturn()
            Container.watchTransferTimelineReloader.register { timelines }
            Container.migraineLogStore.useProduction()
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { userInfo in
                sent.withLock { $0.append(userInfo) }
                return DeferredTask {}.eraseToAnyUnitOfWork()
            }
            Container.watchSession.register { session }
            try await Container.pressureReportStore().keep(PressureReport(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: now,
                threeHourChange: nil,
                unit: .hectopascals,
                mainKind: .jointPain(.knees)
            )).execute()
            let keeper = Container.recentLogKeeper()
            let keeping = Task { await keeper.run() }
            Container.intentGate().open()

            _ = try await LogMainPainIntent().perform()

            let entries = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            let shown = try await Container.recentLogStore().newest().execute()
            keeping.cancel()
            await keeping.value
            #expect(entries.map(\.kind) == [.jointPain(.knees)])
            #expect(entries.map(\.start) == [now])
            #expect(shown == RecentLog(entries: entries))
            verify(timelines).reloadAllTimelines().called(.once)
            return entries
        }
        let userInfos = sent.withLock { $0 }
        #expect(userInfos.count == 1)
        try await withTestContainer {
            Container.migraineReceiver.useProduction()
            Container.receivedMigraineIDs.useProduction()
            Container.migraineLogStore.useProduction()
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let receiver = Container.migraineReceiver()

            for userInfo in userInfos + userInfos {
                await receiver.receive(userInfo)
            }

            let actual = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            #expect(actual == logged)
        }
    }

    @Test func aSecondTapLogsNothingMore() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_435_840)
            Container.intentGate.useProduction()
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now)
            Container.migraineLogClock.register { wallClock }
            Container.pressureReportStore.useProduction()
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            Container.pressureReportReceiver.useProduction()
            Container.migraineSender.useProduction()
            Container.recentEntries.useProduction()
            Container.recentLogStore.useProduction()
            Container.recentLogKeeper.useProduction()
            Container.siriLogQueue.useProduction()
            Container.watchSiriIntentsClock.register { AnyClock(TestClock()) }
            Container.painLogger.useProduction()
            let timelines = MockTimelineReloader()
            given(timelines).reloadAllTimelines().willReturn()
            Container.watchTransferTimelineReloader.register { timelines }
            Container.migraineLogStore.useProduction()
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            try await Container.pressureReportStore().keep(PressureReport(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: now,
                threeHourChange: nil,
                unit: .hectopascals,
                mainKind: .headache
            )).execute()
            let keeper = Container.recentLogKeeper()
            let keeping = Task { await keeper.run() }
            Container.intentGate().open()

            _ = try await LogMainPainIntent().perform()
            _ = try await LogMainPainIntent().perform()

            let entries = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            let shown = try await Container.recentLogStore().newest().execute()
            keeping.cancel()
            await keeping.value
            #expect(entries.map(\.kind) == [.headache])
            #expect(shown == RecentLog(entries: entries))
            verify(session).transferUserInfo(.any).called(.once)
        }
    }

    // The system draws the button again, and may suspend the app, as soon as the intent returns. The store is
    // slow to write, so an intent that didn't wait would be done first.
    @Test func itReturnsOnceWhatTheButtonShowsIsKept() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_435_840)
            Container.intentGate.useProduction()
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now)
            Container.migraineLogClock.register { wallClock }
            Container.pressureReportStore.useProduction()
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            Container.pressureReportReceiver.useProduction()
            Container.migraineSender.useProduction()
            Container.recentEntries.useProduction()
            Container.recentLogKeeper.useProduction()
            Container.siriLogQueue.useProduction()
            Container.watchSiriIntentsClock.register { AnyClock(TestClock()) }
            Container.painLogger.useProduction()
            let timelines = MockTimelineReloader()
            given(timelines).reloadAllTimelines().willReturn()
            Container.watchTransferTimelineReloader.register { timelines }
            Container.migraineLogStore.useProduction()
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            try await Container.pressureReportStore().keep(PressureReport(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: now,
                threeHourChange: nil,
                unit: .hectopascals,
                mainKind: .headache
            )).execute()
            let kept = Mutex<[RecentLog]>([])
            let store = MockRecentLogStore()
            given(store)
                .newest().willProduce { DeferredTask { RecentLog() }.eraseToAnyUnitOfWork() }
                .keep(.any).willProduce { log in
                    DeferredTask {
                        for _ in 0 ..< 1_000 { await Task.yield() }
                        kept.withLock { $0.append(log) }
                    }
                    .eraseToAnyUnitOfWork()
                }
            Container.recentLogStore.register { store }
            let keeper = Container.recentLogKeeper()
            let keeping = Task { await keeper.run() }
            Container.intentGate().open()

            _ = try await LogMainPainIntent().perform()

            let actual = kept.withLock { $0 }
            let entries = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            keeping.cancel()
            await keeping.value
            #expect(actual == [RecentLog(entries: entries)])
            verify(timelines).reloadAllTimelines().called(.once)
        }
    }

    // As after the app was ended: the watch's log drops an entry once the iPhone has it, so only what the
    // last launch kept for the button knows of it.
    @Test func aTapAfterARelaunchDoesntRepeatWhatTheLastLaunchLogged() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_435_840)
            Container.intentGate.useProduction()
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now)
            Container.migraineLogClock.register { wallClock }
            Container.pressureReportStore.useProduction()
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            Container.pressureReportReceiver.useProduction()
            Container.migraineSender.useProduction()
            Container.recentEntries.useProduction()
            Container.siriLogQueue.useProduction()
            Container.watchSiriIntentsClock.register { AnyClock(TestClock()) }
            Container.painLogger.useProduction()
            Container.migraineLogStore.useProduction()
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let earlier = RecentLog(entries: [MigraineEntry(start: now.addingTimeInterval(-600))])
            // What the last launch kept is there only once the keeper has been waited for, so an intent that
            // logged before it waited would log a repeat.
            let recentEntries = Container.recentEntries()
            let keeper = MockRecentLogKeeper()
            given(keeper).waitUntilNewestKept().willProduce { recentEntries.restore(earlier, at: now) }
            Container.recentLogKeeper.register { keeper }
            Container.intentGate().open()

            _ = try await LogMainPainIntent().perform()

            let entries = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            #expect(entries.isEmpty)
            verify(session).transferUserInfo(.any).called(.never)
        }
    }

    // One the record doesn't hold, as an answer to the iPhone's question is kept in the log alone.
    @Test func aTapThatWouldRepeatAnEntryInTheLogAloneShowsThatEntry() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_435_840)
            Container.intentGate.useProduction()
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now)
            Container.migraineLogClock.register { wallClock }
            Container.pressureReportStore.useProduction()
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            Container.pressureReportReceiver.useProduction()
            Container.migraineSender.useProduction()
            Container.recentEntries.useProduction()
            Container.recentLogStore.useProduction()
            Container.recentLogKeeper.useProduction()
            Container.siriLogQueue.useProduction()
            Container.watchSiriIntentsClock.register { AnyClock(TestClock()) }
            Container.painLogger.useProduction()
            let timelines = MockTimelineReloader()
            given(timelines).reloadAllTimelines().willReturn()
            Container.watchTransferTimelineReloader.register { timelines }
            Container.migraineLogStore.useProduction()
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let earlier = MigraineEntry(start: now.addingTimeInterval(-600))
            try await Container.migraineLogStore().append(earlier).execute()
            let expected = RecentLog(entries: [earlier])
            let keeper = Container.recentLogKeeper()
            let keeping = Task { await keeper.run() }
            Container.intentGate().open()

            _ = try await LogMainPainIntent().perform()

            let entries = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            let shown = try await Container.recentLogStore().newest().execute()
            keeping.cancel()
            await keeping.value
            #expect(entries == [earlier])
            #expect(shown == expected)
            verify(session).transferUserInfo(.any).called(.never)
        }
    }

    @Test func aSaveThatFailsIsShownAndTheNextTapThatSavesClearsIt() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_435_840)
            Container.intentGate.useProduction()
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now)
            Container.migraineLogClock.register { wallClock }
            Container.pressureReportStore.useProduction()
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            Container.pressureReportReceiver.useProduction()
            Container.migraineSender.useProduction()
            Container.recentEntries.useProduction()
            Container.recentLogStore.useProduction()
            Container.recentLogKeeper.useProduction()
            Container.siriLogQueue.useProduction()
            Container.watchSiriIntentsClock.register { AnyClock(TestClock()) }
            Container.painLogger.useProduction()
            let timelines = MockTimelineReloader()
            given(timelines).reloadAllTimelines().willReturn()
            Container.watchTransferTimelineReloader.register { timelines }
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let fails = Mutex(true)
            let log = MockMigraineLogStore()
            given(log)
                .entries(in: .any).willProduce { _ in DeferredTask { [] }.eraseToAnyUnitOfWork() }
                .append(.any).willProduce { _ in
                    DeferredTask { if fails.withLock({ $0 }) { throw MigraineLogError.cannotSave } }.eraseToAnyUnitOfWork()
                }
            Container.migraineLogStore.register { log }
            try await Container.pressureReportStore().keep(PressureReport(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: now,
                threeHourChange: nil,
                unit: .hectopascals,
                mainKind: .headache
            )).execute()
            let keeper = Container.recentLogKeeper()
            let keeping = Task { await keeper.run() }
            Container.intentGate().open()

            _ = try await LogMainPainIntent().perform()
            let failed = try await Container.recentLogStore().newest().execute()
            fails.withLock { $0 = false }
            _ = try await LogMainPainIntent().perform()
            let saved = try await Container.recentLogStore().newest().execute()
            keeping.cancel()
            await keeping.value

            #expect(failed.entries.isEmpty)
            #expect(failed.isUnsaved(.headache, at: now))
            #expect(saved.entries.map(\.kind) == [.headache])
            #expect(!saved.isUnsaved(.headache, at: now))
            verify(session).transferUserInfo(.any).called(.once)
        }
    }

    // A migraine would be a guess, as for Siri. The button can't be drawn from such a report either.
    @Test func withAReportThatCantBeReadNothingIsLogged() async throws {
        await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_435_840)
            Container.intentGate.useProduction()
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now)
            Container.migraineLogClock.register { wallClock }
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            Container.pressureReportReceiver.useProduction()
            Container.migraineSender.useProduction()
            Container.recentEntries.useProduction()
            Container.recentLogStore.useProduction()
            Container.recentLogKeeper.useProduction()
            Container.siriLogQueue.useProduction()
            Container.watchSiriIntentsClock.register { AnyClock(TestClock()) }
            Container.painLogger.useProduction()
            let timelines = MockTimelineReloader()
            given(timelines).reloadAllTimelines().willReturn()
            Container.watchTransferTimelineReloader.register { timelines }
            Container.migraineLogStore.useProduction()
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let reports = MockPressureReportStore()
            given(reports).newest().willProduce { DeferredTask { throw PressureReportStoreError.cannotRead }.eraseToAnyUnitOfWork() }
            Container.pressureReportStore.register { reports }
            let keeper = Container.recentLogKeeper()
            let keeping = Task { await keeper.run() }
            Container.intentGate().open()

            await #expect(throws: PainLogger.Failure.mainKindUnknown) { _ = try await LogMainPainIntent().perform() }

            keeping.cancel()
            await keeping.value
            verify(session).transferUserInfo(.any).called(.never)
        }
    }

    // As in the widget's own process, where nothing opens the gate. Nothing past the gate is registered, so
    // an intent that went on would stop the process.
    @Test func atAGateThatNeverOpensItFailsAfterTenSeconds() async throws {
        try await withTestContainer {
            Container.intentGate.useProduction()
            let clock = TestClock()
            Container.watchSiriIntentsClock.register { AnyClock(clock) }
            let ended = Mutex(false)

            let performing = Task {
                defer { ended.withLock { $0 = true } }
                _ = try await LogMainPainIntent().perform()
            }
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(10))
            await clock.advance(by: .milliseconds(9_999))
            let endedEarly = ended.withLock { $0 }
            await clock.advance(by: .milliseconds(1))

            await #expect(throws: Afluent.TimeoutError.self) { try await performing.value }
            #expect(!endedEarly)
        }
    }

    @available(anyAppleOS 27.0, *)
    @Test func itRunsInTheAppsProcessAlone() {
        #expect(LogMainPainIntent.allowedExecutionTargets == .main)
    }
}
#endif
