import Afluent
import Clocks
import DependencyInjection
import Foundation
import HealthService
import MigraineLog
import MigraineLogging
import Mockable
import Synchronization
import Testing
@testable import SiriIntents

// Logging against the real log in memory, the real record of unkept migraines and the real queues, with
// Health, the device's lock and the time of day mocked; the device is unlocked unless a test says
// otherwise. The clock never advances, so no wait runs out. Now is 2026-12-16 15:44 UTC, 1_797_435_840, a Wednesday.
@Suite(.timeLimit(.minutes(1)))
struct PainLoggerTests {
    private struct Declined: Error {}

    @Test func withNoKindSaidTheMainKindIsLoggedNowAndTheAnswerSaysSo() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_435_840)
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now)
            Container.migraineLogClock.register { wallClock }
            let mainKind = MockMainPainKindPreference()
            given(mainKind).kind.willReturn(.jointPain(.knees))
            Container.mainPainKindPreference.register { mainKind }
            Container.migraineLogStore.useProduction()
            Container.unkeptMigraines.useProduction()
            Container.pendingHealthRemovals.useProduction()
            Container.lostMigraines.useProduction()
            Container.healthWriteQueue.useProduction()
            Container.healthService.register { MockHealthService() }
            Container.siriIntentsClock.register { AnyClock(TestClock()) }
            Container.painLogger.useProduction()
            Container.siriLogQueue.useProduction()
            let lock = MockDeviceLock()
            given(lock).isLocked().willReturn(false)
            Container.deviceLock.register { lock }
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .gmt
            let expected = "Logged joint pain in the knees at 3:44\u{202F}PM. You can delete it in Headfront's History."

            let actual = try await Container.painLogger().log(nil, startingAt: nil, locale: Locale(identifier: "en_US"), calendar: calendar) {
                Issue.record("Nothing is repeated, so nothing is asked")
            }

            let entries = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            #expect(actual == expected)
            #expect(entries.map(\.start) == [now])
            #expect(entries.map(\.kind) == [.jointPain(.knees)])
        }
    }

    /// A kind and how long before now it started, and what Siri says of it in a locale.
    struct Logged: Sendable {
        let kind: PainKind
        let ago: TimeInterval
        let locale: String
        let sentence: String
    }

    private static let day: TimeInterval = 86_400
    private static let logged = [
        Logged(kind: .migraine, ago: 0, locale: "en_US", sentence: "Logged a migraine at 3:44\u{202F}PM. \(whereToDelete)"),
        Logged(kind: .headache, ago: 3_600, locale: "en_GB", sentence: "Logged a headache at 14:44. \(whereToDelete)"),
        Logged(kind: .backPain, ago: 56_640, locale: "en_US", sentence: "Logged back pain at 12:00\u{202F}AM. \(whereToDelete)"),
        Logged(kind: .backPain, ago: 57_600, locale: "en_US", sentence: "Logged back pain yesterday at 11:44\u{202F}PM. \(whereToDelete)"),
        Logged(
            kind: .jointPain(nil), ago: 2 * day, locale: "en_US",
            sentence: "Logged joint pain on December 14 at 3:44\u{202F}PM. \(whereToDelete)"
        ),
        Logged(kind: .jointPain(nil), ago: 2 * day, locale: "en_GB", sentence: "Logged joint pain on 14 December at 15:44. \(whereToDelete)"),
        Logged(
            kind: .migraine, ago: 365 * day, locale: "en_US",
            sentence: "Logged a migraine on December 16, 2025 at 3:44\u{202F}PM. \(whereToDelete)"
        )
    ]
    private static let whereToDelete = "You can delete it in Headfront's History."

    // On the person's clock, by the day told from today.
    @Test(arguments: logged)
    func theKindSaidIsLoggedFromTheStartGiven(expected: Logged) async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_435_840)
            let start = now.addingTimeInterval(-expected.ago)
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now)
            Container.migraineLogClock.register { wallClock }
            let mainKind = MockMainPainKindPreference()
            given(mainKind).kind.willReturn(.other(name: try PainName("Sinus pain")))
            Container.mainPainKindPreference.register { mainKind }
            Container.migraineLogStore.useProduction()
            Container.unkeptMigraines.useProduction()
            Container.pendingHealthRemovals.useProduction()
            Container.lostMigraines.useProduction()
            Container.healthWriteQueue.useProduction()
            let health = MockHealthService()
            given(health).needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            given(health).save(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.healthService.register { health }
            Container.siriIntentsClock.register { AnyClock(TestClock()) }
            Container.painLogger.useProduction()
            Container.siriLogQueue.useProduction()
            let lock = MockDeviceLock()
            given(lock).isLocked().willReturn(false)
            Container.deviceLock.register { lock }
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .gmt

            let actual = try await Container.painLogger().log(
                expected.kind,
                startingAt: start,
                locale: Locale(identifier: expected.locale),
                calendar: calendar
            ) {
                Issue.record("Nothing is repeated, so nothing is asked")
            }

            let entries = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            #expect(actual == expected.sentence)
            #expect(entries.map(\.start) == [start])
            #expect(entries.map(\.kind) == [expected.kind])
        }
    }

    // Tomorrow at 3 PM, or one second from now: Siri says so, and nothing is logged.
    @Test(arguments: [1.0, 86_400])
    func aStartStillToComeIsRefusedAndNothingIsLogged(offset: TimeInterval) async throws {
        await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_435_840)
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now)
            Container.migraineLogClock.register { wallClock }
            Container.mainPainKindPreference.register { MockMainPainKindPreference() }
            let log = MockMigraineLogStore()
            Container.migraineLogStore.register { log }
            Container.unkeptMigraines.useProduction()
            Container.pendingHealthRemovals.useProduction()
            Container.lostMigraines.useProduction()
            Container.healthWriteQueue.useProduction()
            Container.healthService.register { MockHealthService() }
            Container.siriIntentsClock.register { AnyClock(TestClock()) }
            Container.painLogger.useProduction()
            Container.siriLogQueue.useProduction()
            let lock = MockDeviceLock()
            given(lock).isLocked().willReturn(false)
            Container.deviceLock.register { lock }

            await #expect(throws: PainLogger.Failure.startStillToCome) {
                try await Container.painLogger().log(
                    .migraine,
                    startingAt: now.addingTimeInterval(offset),
                    locale: Locale(identifier: "en_US"),
                    calendar: Calendar(identifier: .gregorian)
                ) {}
            }

            verify(log).append(.any).called(.never)
            #expect(PainLogger.Failure.startStillToCome.sentence == "That time hasn't come yet. When did it start?")
        }
    }

    // Twice over: refused, the log keeps the one it holds; confirmed, it takes another.
    @Test func aProbableRepeatIsLoggedOnlyOnceThePersonSaysSo() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_435_840)
            let first = MigraineEntry(start: now.addingTimeInterval(-600), kind: .backPain)
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now)
            Container.migraineLogClock.register { wallClock }
            Container.mainPainKindPreference.register { MockMainPainKindPreference() }
            Container.migraineLogStore.useProduction()
            Container.unkeptMigraines.useProduction()
            Container.pendingHealthRemovals.useProduction()
            Container.lostMigraines.useProduction()
            Container.healthWriteQueue.useProduction()
            Container.healthService.register { MockHealthService() }
            Container.siriIntentsClock.register { AnyClock(TestClock()) }
            Container.painLogger.useProduction()
            Container.siriLogQueue.useProduction()
            let lock = MockDeviceLock()
            given(lock).isLocked().willReturn(false)
            Container.deviceLock.register { lock }
            let sut = Container.painLogger()
            let log = Container.migraineLogStore()
            let ever = DateInterval(start: .distantPast, end: .distantFuture)
            try await log.append(first).execute()

            await #expect(throws: Declined.self) {
                try await sut.log(.backPain, startingAt: nil, locale: Locale(identifier: "en_US"), calendar: .current) {
                    throw Declined()
                }
            }
            let afterDeclining = try await log.entries(in: ever).execute()
            var asked = 0
            _ = try await sut.log(.backPain, startingAt: nil, locale: Locale(identifier: "en_US"), calendar: .current) {
                asked += 1
            }
            let afterConfirming = try await log.entries(in: ever).execute()

            #expect(afterDeclining == [first])
            #expect(asked == 1)
            #expect(afterConfirming.count == 2)
        }
    }

    @Test func theQuestionAboutARepeatIsShort() {
        #expect(PainLogger.repeatQuestion == "You may have logged this already. Log another?")
    }

    // Before the device's first unlock the key can't be read and the store can't be opened, so neither
    // look nor save works: Siri says it wasn't logged, and Health and the record hold nothing of it.
    @Test(arguments: [MigraineLogError.dataKeyUnavailable, .cannotOpenStore, .cannotSave, .missingDataKey])
    func aSaveThatFailsIsSaidAndNothingIsKept(error: MigraineLogError) async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_435_840)
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now)
            Container.migraineLogClock.register { wallClock }
            Container.mainPainKindPreference.register { MockMainPainKindPreference() }
            let tried = SingleValueSubject<MigraineEntry>()
            let log = MockMigraineLogStore()
            given(log)
                .entries(in: .any).willProduce { _ in DeferredTask { throw error }.eraseToAnyUnitOfWork() }
                .append(.any).willProduce { entry in
                    try? tried.send(entry)
                    return DeferredTask { throw error }.eraseToAnyUnitOfWork()
                }
            Container.migraineLogStore.register { log }
            Container.unkeptMigraines.useProduction()
            Container.pendingHealthRemovals.useProduction()
            Container.lostMigraines.useProduction()
            Container.healthWriteQueue.useProduction()
            let health = MockHealthService()
            Container.healthService.register { health }
            Container.siriIntentsClock.register { AnyClock(TestClock()) }
            Container.painLogger.useProduction()
            Container.siriLogQueue.useProduction()
            let lock = MockDeviceLock()
            given(lock).isLocked().willReturn(false)
            Container.deviceLock.register { lock }

            await #expect(throws: PainLogger.Failure.notSaved) {
                try await Container.painLogger().log(.migraine, startingAt: nil, locale: Locale(identifier: "en_US"), calendar: .current) {}
            }

            try await Container.healthWriteQueue().enqueue { }
            let entry = try await tried.execute()
            verify(health).save(.any).called(.never)
            #expect(!Container.unkeptMigraines().contains(entry.id))
            // Siri said so, so the app's card doesn't say it again.
            #expect(Container.lostMigraines().entries.isEmpty)
            #expect(PainLogger.Failure.notSaved.sentence
                == "That wasn't logged. If your device has just restarted, unlock it once and ask again. Otherwise, log it in Headfront.")
        }
    }

    // The save waits at a gate the test opens: the answer comes only after it, though its reader has had
    // its turns on the serial executor both run on.
    @Test func nothingIsSaidUntilTheSaveHasEnded() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_435_840)
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now)
            Container.migraineLogClock.register { wallClock }
            Container.mainPainKindPreference.register { MockMainPainKindPreference() }
            let saving = SingleValueSubject<Void>()
            let mayEnd = SingleValueSubject<Void>()
            let log = MockMigraineLogStore()
            given(log)
                .entries(in: .any).willProduce { _ in DeferredTask { [] }.eraseToAnyUnitOfWork() }
                .append(.any).willProduce { _ in
                    DeferredTask {
                        try? saving.send()
                        try await mayEnd.execute()
                    }.eraseToAnyUnitOfWork()
                }
            Container.migraineLogStore.register { log }
            Container.unkeptMigraines.useProduction()
            Container.pendingHealthRemovals.useProduction()
            Container.lostMigraines.useProduction()
            Container.healthWriteQueue.useProduction()
            Container.healthService.register { MockHealthService() }
            Container.siriIntentsClock.register { AnyClock(TestClock()) }
            Container.painLogger.useProduction()
            Container.siriLogQueue.useProduction()
            let lock = MockDeviceLock()
            given(lock).isLocked().willReturn(false)
            Container.deviceLock.register { lock }
            let sut = Container.painLogger()
            let answered = SingleValueSubject<String>()

            let executor: QueueExecutor = .queue(label: "nothingIsSaidUntilTheSaveHasEnded")

            let logging = Task(executorPreference: executor) {
                try answered.send(try await sut.log(.backPain, startingAt: nil, locale: Locale(identifier: "en_US"), calendar: .current) {})
            }
            try await saving.execute()
            for _ in 0 ..< 100 {
                await Task(executorPreference: executor) {}.value
            }
            let answeredWhileSaving = answered.isCompleted
            try mayEnd.send()
            try await logging.value
            let actual = try await answered.execute()

            #expect(!answeredWhileSaving)
            #expect(actual.hasPrefix("Logged back pain at "))
        }
    }

    // One copy, without asking for access, and the record then lets it go, so a screen's catch-up
    // finds it in Health's own list rather than writing it again.
    @Test func aMigraineIsCopiedToHealthOnceWithoutAskingForAccess() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_435_840)
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now)
            Container.migraineLogClock.register { wallClock }
            Container.mainPainKindPreference.register { MockMainPainKindPreference() }
            Container.migraineLogStore.useProduction()
            Container.unkeptMigraines.useProduction()
            Container.pendingHealthRemovals.useProduction()
            Container.lostMigraines.useProduction()
            Container.healthWriteQueue.useProduction()
            let health = MockHealthService()
            given(health).needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            given(health).save(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.healthService.register { health }
            Container.siriIntentsClock.register { AnyClock(TestClock()) }
            Container.painLogger.useProduction()
            Container.siriLogQueue.useProduction()
            let lock = MockDeviceLock()
            given(lock).isLocked().willReturn(false)
            Container.deviceLock.register { lock }

            _ = try await Container.painLogger().log(.migraine, startingAt: nil, locale: Locale(identifier: "en_US"), calendar: .current) {}

            try await Container.healthWriteQueue().enqueue { }
            let entries = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            let entry = try #require(entries.first)
            verify(health).save(.value(entry)).called(.once)
            verify(health).requestAuthorization().called(.never)
            #expect(!Container.unkeptMigraines().contains(entry.id))
        }
    }

    @Test func anIntentCancelledBeforeTheSaveLogsNothing() async throws {
        await withTestContainer {
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(Date(timeIntervalSince1970: 1_797_435_840))
            Container.migraineLogClock.register { wallClock }
            Container.mainPainKindPreference.register { MockMainPainKindPreference() }
            let log = MockMigraineLogStore()
            given(log).entries(in: .any).willProduce { _ in DeferredTask { [] }.eraseToAnyUnitOfWork() }
            Container.migraineLogStore.register { log }
            Container.unkeptMigraines.useProduction()
            Container.pendingHealthRemovals.useProduction()
            Container.lostMigraines.useProduction()
            Container.healthWriteQueue.useProduction()
            Container.healthService.register { MockHealthService() }
            Container.siriIntentsClock.register { AnyClock(TestClock()) }
            Container.painLogger.useProduction()
            Container.siriLogQueue.useProduction()
            let lock = MockDeviceLock()
            given(lock).isLocked().willReturn(false)
            Container.deviceLock.register { lock }
            let sut = Container.painLogger()

            let logging = Task {
                withUnsafeCurrentTask { $0?.cancel() }
                return try await sut.log(.migraine, startingAt: nil, locale: Locale(identifier: "en_US"), calendar: .current) {}
            }

            await #expect(throws: CancellationError.self) { try await logging.value }
            verify(log).append(.any).called(.never)
        }
    }

    // The main kind is back pain, which the log holds an entry of ten minutes before now or doesn't: the
    // answer is the same either way, asks nothing, and names the kind only when the person said it.
    @Test(arguments: [
        (nil, "Logged your pain at 3:44\u{202F}PM. You can delete it in Headfront's History."),
        (PainKind.backPain, "Logged back pain at 3:44\u{202F}PM. You can delete it in Headfront's History.")
    ])
    func onALockedDeviceARepeatIsLoggedUnaskedInTheWordsOfAnyOtherEntry(kind: PainKind?, expected: String) async throws {
        for isRepeated in [false, true] {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_435_840)
                let wallClock = MockWallClock()
                given(wallClock).now.willReturn(now)
                Container.migraineLogClock.register { wallClock }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.backPain)
                Container.mainPainKindPreference.register { mainKind }
                Container.migraineLogStore.useProduction()
                Container.healthService.register { MockHealthService() }
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.healthWriteQueue.useProduction()
                Container.siriIntentsClock.register { AnyClock(TestClock()) }
                Container.painLogger.useProduction()
                Container.siriLogQueue.useProduction()
                let lock = MockDeviceLock()
                given(lock).isLocked().willReturn(true)
                Container.deviceLock.register { lock }
                let log = Container.migraineLogStore()
                if isRepeated {
                    try await log.append(MigraineEntry(start: now.addingTimeInterval(-600), kind: .backPain)).execute()
                }
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = .gmt

                let actual = try await Container.painLogger().log(kind, startingAt: nil, locale: Locale(identifier: "en_US"), calendar: calendar) {
                    Issue.record("A locked device asks nothing")
                }

                let entries = try await log.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                #expect(actual == expected)
                #expect(entries.count == (isRepeated ? 2 : 1))
            }
        }
    }

    // Unlocked when it asks, locked by the time the person says to log it.
    @Test func aDeviceLockedWhileTheQuestionWaitsIsNotToldTheMainKind() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_435_840)
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now)
            Container.migraineLogClock.register { wallClock }
            let mainKind = MockMainPainKindPreference()
            given(mainKind).kind.willReturn(.backPain)
            Container.mainPainKindPreference.register { mainKind }
            Container.migraineLogStore.useProduction()
            Container.healthService.register { MockHealthService() }
            Container.unkeptMigraines.useProduction()
            Container.pendingHealthRemovals.useProduction()
            Container.lostMigraines.useProduction()
            Container.healthWriteQueue.useProduction()
            Container.siriIntentsClock.register { AnyClock(TestClock()) }
            Container.painLogger.useProduction()
            Container.siriLogQueue.useProduction()
            let isLocked = Mutex(false)
            let lock = MockDeviceLock()
            given(lock).isLocked().willProduce { isLocked.withLock(\.self) }
            Container.deviceLock.register { lock }
            try await Container.migraineLogStore().append(MigraineEntry(start: now, kind: .backPain)).execute()

            let actual = try await Container.painLogger().log(nil, startingAt: nil, locale: Locale(identifier: "en_US"), calendar: .current) {
                isLocked.withLock { $0 = true }
            }

            #expect(actual.hasPrefix("Logged your pain at "))
        }
    }

    // The first save waits at a gate. The second request, given its turns meanwhile, hasn't looked through
    // the log yet, so it finds the first's entry once it does, and asks.
    @Test func ofTwoRequestsAtOnceTheSecondIsAskedAbout() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_435_840)
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now)
            Container.migraineLogClock.register { wallClock }
            Container.mainPainKindPreference.register { MockMainPainKindPreference() }
            let saving = SingleValueSubject<Void>()
            let mayEnd = SingleValueSubject<Void>()
            let kept = Mutex<[MigraineEntry]>([])
            let log = MockMigraineLogStore()
            given(log)
                .entries(in: .any).willProduce { _ in DeferredTask { kept.withLock(\.self) }.eraseToAnyUnitOfWork() }
                .append(.any).willProduce { entry in
                    DeferredTask {
                        try? saving.send()
                        try await mayEnd.execute()
                        kept.withLock { $0.append(entry) }
                    }.eraseToAnyUnitOfWork()
                }
            Container.migraineLogStore.register { log }
            Container.healthService.register { MockHealthService() }
            Container.unkeptMigraines.useProduction()
            Container.pendingHealthRemovals.useProduction()
            Container.lostMigraines.useProduction()
            Container.healthWriteQueue.useProduction()
            Container.siriIntentsClock.register { AnyClock(TestClock()) }
            Container.painLogger.useProduction()
            Container.siriLogQueue.useProduction()
            let lock = MockDeviceLock()
            given(lock).isLocked().willReturn(false)
            Container.deviceLock.register { lock }
            // Two loggers, as each intent resolves its own.
            let firstLogger = Container.painLogger()
            let secondLogger = Container.painLogger()
            let asked = Mutex(0)
            let executor: QueueExecutor = .queue(label: "ofTwoRequestsAtOnceTheSecondIsAskedAbout")

            let first = Task {
                try await firstLogger.log(.backPain, startingAt: nil, locale: Locale(identifier: "en_US"), calendar: .current) {
                    Issue.record("The first repeats nothing")
                }
            }
            try await saving.execute()
            let second = Task(executorPreference: executor) {
                try await secondLogger.log(.backPain, startingAt: nil, locale: Locale(identifier: "en_US"), calendar: .current) {
                    asked.withLock { $0 += 1 }
                }
            }
            for _ in 0 ..< 100 {
                await Task(executorPreference: executor) {}.value
            }
            verify(log).entries(in: .any).called(.once)
            try mayEnd.send()
            _ = try await first.value
            _ = try await second.value

            #expect(asked.withLock(\.self) == 1)
            #expect(kept.withLock(\.self).count == 2)
        }
    }

    @Test func aQuestionNoOneAnswersHoldsUpNoOtherEntry() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_435_840)
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now)
            Container.migraineLogClock.register { wallClock }
            Container.mainPainKindPreference.register { MockMainPainKindPreference() }
            Container.migraineLogStore.useProduction()
            Container.healthService.register { MockHealthService() }
            Container.unkeptMigraines.useProduction()
            Container.pendingHealthRemovals.useProduction()
            Container.lostMigraines.useProduction()
            Container.healthWriteQueue.useProduction()
            Container.siriIntentsClock.register { AnyClock(TestClock()) }
            Container.painLogger.useProduction()
            Container.siriLogQueue.useProduction()
            let lock = MockDeviceLock()
            given(lock).isLocked().willReturn(false)
            Container.deviceLock.register { lock }
            let sut = Container.painLogger()
            try await Container.migraineLogStore().append(MigraineEntry(start: now, kind: .backPain)).execute()
            let asking = SingleValueSubject<Void>()
            let mayAnswer = SingleValueSubject<Void>()

            let unanswered = Task {
                try await sut.log(.backPain, startingAt: nil, locale: Locale(identifier: "en_US"), calendar: .current) {
                    try asking.send()
                    try await mayAnswer.execute()
                }
            }
            try await asking.execute()
            let actual = try await sut.log(.jointPain(nil), startingAt: nil, locale: Locale(identifier: "en_US"), calendar: .current) {}
            try mayAnswer.send(error: Declined())

            #expect(actual.hasPrefix("Logged joint pain at "))
            await #expect(throws: Declined.self) { try await unanswered.value }
        }
    }

    // The person takes a minute to answer: the pain still started when they said so.
    @Test func theStartIsWhenItWasAskedForThoughTheAnswerComesLater() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_435_840)
            let time = Mutex(now)
            let wallClock = MockWallClock()
            given(wallClock).now.willProduce { time.withLock(\.self) }
            Container.migraineLogClock.register { wallClock }
            Container.mainPainKindPreference.register { MockMainPainKindPreference() }
            Container.migraineLogStore.useProduction()
            Container.healthService.register { MockHealthService() }
            Container.unkeptMigraines.useProduction()
            Container.pendingHealthRemovals.useProduction()
            Container.lostMigraines.useProduction()
            Container.healthWriteQueue.useProduction()
            Container.siriIntentsClock.register { AnyClock(TestClock()) }
            Container.painLogger.useProduction()
            Container.siriLogQueue.useProduction()
            let lock = MockDeviceLock()
            given(lock).isLocked().willReturn(false)
            Container.deviceLock.register { lock }
            let first = MigraineEntry(start: now.addingTimeInterval(-600), kind: .backPain)
            let log = Container.migraineLogStore()
            try await log.append(first).execute()
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .gmt

            let actual = try await Container.painLogger().log(
                .backPain, startingAt: nil, locale: Locale(identifier: "en_US"), calendar: calendar
            ) {
                time.withLock { $0 = now.addingTimeInterval(60) }
            }

            let entries = try await log.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            #expect(entries.map(\.start).sorted() == [first.start, now])
            #expect(actual == "Logged back pain at 3:44\u{202F}PM. You can delete it in Headfront's History.")
        }
    }

    // The save goes on to its end, so the answer is what became of it.
    @Test func anIntentCancelledDuringTheSaveStillSaysItIsLoggedAndCopiesItToHealthOnce() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_435_840)
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now)
            Container.migraineLogClock.register { wallClock }
            Container.mainPainKindPreference.register { MockMainPainKindPreference() }
            let saving = SingleValueSubject<MigraineEntry>()
            let mayEnd = SingleValueSubject<Void>()
            let log = MockMigraineLogStore()
            given(log)
                .entries(in: .any).willProduce { _ in DeferredTask { [] }.eraseToAnyUnitOfWork() }
                .append(.any).willProduce { entry in
                    DeferredTask {
                        try? saving.send(entry)
                        try await mayEnd.execute()
                    }.eraseToAnyUnitOfWork()
                }
            Container.migraineLogStore.register { log }
            let health = MockHealthService()
            given(health).needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            given(health).save(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.healthService.register { health }
            Container.unkeptMigraines.useProduction()
            Container.pendingHealthRemovals.useProduction()
            Container.lostMigraines.useProduction()
            Container.healthWriteQueue.useProduction()
            Container.siriIntentsClock.register { AnyClock(TestClock()) }
            Container.painLogger.useProduction()
            Container.siriLogQueue.useProduction()
            let lock = MockDeviceLock()
            given(lock).isLocked().willReturn(false)
            Container.deviceLock.register { lock }
            let sut = Container.painLogger()

            let logging = Task {
                try await sut.log(.migraine, startingAt: nil, locale: Locale(identifier: "en_US"), calendar: .current) {}
            }
            let entry = try await saving.execute()
            logging.cancel()
            try mayEnd.send()
            let actual = try await logging.value
            try await Container.healthWriteQueue().enqueue { }

            #expect(actual.hasPrefix("Logged a migraine at "))
            verify(log).append(.any).called(.once)
            verify(health).save(.value(entry)).called(.once)
            #expect(!Container.unkeptMigraines().contains(entry.id))
        }
    }

    // No one hears the answer by then, so the app shows it.
    @Test func anIntentCancelledDuringASaveThatFailsHandsTheEntryToTheAppsCard() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_435_840)
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now)
            Container.migraineLogClock.register { wallClock }
            Container.mainPainKindPreference.register { MockMainPainKindPreference() }
            let saving = SingleValueSubject<MigraineEntry>()
            let mayEnd = SingleValueSubject<Void>()
            let log = MockMigraineLogStore()
            given(log)
                .entries(in: .any).willProduce { _ in DeferredTask { [] }.eraseToAnyUnitOfWork() }
                .append(.any).willProduce { entry in
                    DeferredTask {
                        try? saving.send(entry)
                        try await mayEnd.execute()
                        throw MigraineLogError.cannotSave
                    }.eraseToAnyUnitOfWork()
                }
            Container.migraineLogStore.register { log }
            let health = MockHealthService()
            given(health).needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            given(health).save(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.healthService.register { health }
            Container.unkeptMigraines.useProduction()
            Container.pendingHealthRemovals.useProduction()
            Container.lostMigraines.useProduction()
            Container.healthWriteQueue.useProduction()
            Container.siriIntentsClock.register { AnyClock(TestClock()) }
            Container.painLogger.useProduction()
            Container.siriLogQueue.useProduction()
            let lock = MockDeviceLock()
            given(lock).isLocked().willReturn(false)
            Container.deviceLock.register { lock }
            let sut = Container.painLogger()

            let logging = Task {
                try await sut.log(.migraine, startingAt: nil, locale: Locale(identifier: "en_US"), calendar: .current) {}
            }
            let entry = try await saving.execute()
            logging.cancel()
            try mayEnd.send()
            await #expect(throws: PainLogger.Failure.notSaved) { try await logging.value }
            try await Container.healthWriteQueue().enqueue { }
            let expected = [entry]

            let lost = Container.lostMigraines().entries
            #expect(lost.map(\.entry) == expected)
            #expect(lost.map(\.change) == [.save])
            #expect(lost.map(\.standing) == [.failed])
            verify(health).save(.any).called(.never)
            #expect(!Container.unkeptMigraines().contains(entry.id))
        }
    }

    @Test func anIntentCancelledDuringTheLookLogsNothing() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_435_840)
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now)
            Container.migraineLogClock.register { wallClock }
            Container.mainPainKindPreference.register { MockMainPainKindPreference() }
            let looking = SingleValueSubject<Void>()
            let mayEnd = SingleValueSubject<Void>()
            let log = MockMigraineLogStore()
            given(log).entries(in: .any).willProduce { _ in
                DeferredTask {
                    try? looking.send()
                    try await mayEnd.execute()
                    return []
                }.eraseToAnyUnitOfWork()
            }
            Container.migraineLogStore.register { log }
            Container.healthService.register { MockHealthService() }
            Container.unkeptMigraines.useProduction()
            Container.pendingHealthRemovals.useProduction()
            Container.lostMigraines.useProduction()
            Container.healthWriteQueue.useProduction()
            Container.siriIntentsClock.register { AnyClock(TestClock()) }
            Container.painLogger.useProduction()
            Container.siriLogQueue.useProduction()
            let lock = MockDeviceLock()
            given(lock).isLocked().willReturn(false)
            Container.deviceLock.register { lock }
            let sut = Container.painLogger()

            let logging = Task {
                try await sut.log(.migraine, startingAt: nil, locale: Locale(identifier: "en_US"), calendar: .current) {}
            }
            try await looking.execute()
            logging.cancel()
            try mayEnd.send()

            await #expect(throws: CancellationError.self) { try await logging.value }
            verify(log).append(.any).called(.never)
        }
    }
}
