import Afluent
import Clocks
import DependencyInjection
import Foundation
import MigraineLog
import Mockable
import Synchronization
import Testing
import WatchTransfer
@testable import WatchSiriIntents

// Logging through the real sender, record of recent entries and queue, over a mocked watch session. The
// log and the report store are the real ones in memory unless a test steers them. The clock never
// advances unless a test says so, so no wait runs out. Now is 2026-12-16 15:44 UTC, 1_797_435_840.
@Suite(.timeLimit(.minutes(1)))
struct PainLoggerTests {
    private struct Declined: Error {}

    @Test func withNoKindSaidTheReportsMainKindIsLoggedNowAndSentAndTheAnswerSaysSo() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_435_840)
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now)
            Container.migraineLogClock.register { wallClock }
            Container.pressureReportStore.useProduction()
            Container.migraineLogStore.useProduction()
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            Container.pressureReportReceiver.useProduction()
            Container.migraineSender.useProduction()
            Container.recentEntries.useProduction()
            Container.siriLogQueue.useProduction()
            Container.watchSiriIntentsClock.register { AnyClock(TestClock()) }
            Container.painLogger.useProduction()
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .gmt
            try await Container.pressureReportStore().keep(PressureReport(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: now,
                threeHourChange: nil,
                unit: .hectopascals,
                mainKind: .jointPain(.knees)
            )).execute()
            let expected = "Logged joint pain in the knees at 3:44\u{202F}PM. You can delete it in Headfront's History on your iPhone."

            let actual = try await Container.painLogger().log(nil, locale: Locale(identifier: "en_US"), calendar: calendar) { _ in
                Issue.record("Nothing is repeated, so nothing is asked")
            }

            let entries = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            #expect(actual == expected)
            #expect(entries.map(\.start) == [now])
            #expect(entries.map(\.kind) == [.jointPain(.knees)])
            verify(session).transferUserInfo(.any).called(.once)
        }
    }

    @Test func withNoKindSaidAndNoReportYetAMigraineIsLogged() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_435_840)
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now)
            Container.migraineLogClock.register { wallClock }
            Container.pressureReportStore.useProduction()
            Container.migraineLogStore.useProduction()
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            Container.pressureReportReceiver.useProduction()
            Container.migraineSender.useProduction()
            Container.recentEntries.useProduction()
            Container.siriLogQueue.useProduction()
            Container.watchSiriIntentsClock.register { AnyClock(TestClock()) }
            Container.painLogger.useProduction()
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .gmt

            let actual = try await Container.painLogger().log(nil, locale: Locale(identifier: "en_GB"), calendar: calendar) { _ in
                Issue.record("Nothing is repeated, so nothing is asked")
            }

            let entries = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            #expect(actual == "Logged a migraine at 15:44. You can delete it in Headfront's History on your iPhone.")
            #expect(entries.map(\.kind) == [.migraine])
        }
    }

    // Rather than a migraine for a person whose main kind may be another.
    @Test func withNoKindSaidAndAReportThatCannotBeReadNothingIsLogged() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_435_840)
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now)
            Container.migraineLogClock.register { wallClock }
            let reports = MockPressureReportStore()
            given(reports).newest().willProduce { DeferredTask { throw PressureReportStoreError.cannotRead }.eraseToAnyUnitOfWork() }
            Container.pressureReportStore.register { reports }
            Container.migraineLogStore.useProduction()
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            Container.pressureReportReceiver.useProduction()
            Container.migraineSender.useProduction()
            Container.recentEntries.useProduction()
            Container.siriLogQueue.useProduction()
            Container.watchSiriIntentsClock.register { AnyClock(TestClock()) }
            Container.painLogger.useProduction()
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .gmt

            await #expect(throws: PainLogger.Failure.mainKindUnknown) {
                try await Container.painLogger().log(nil, locale: Locale(identifier: "en_US"), calendar: calendar) { _ in }
            }

            let entries = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            #expect(entries.isEmpty)
        }
    }

    @Test func aKindSaidIsLoggedThoughTheReportCannotBeRead() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_435_840)
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now)
            Container.migraineLogClock.register { wallClock }
            let reports = MockPressureReportStore()
            given(reports).newest().willProduce { DeferredTask { throw PressureReportStoreError.cannotRead }.eraseToAnyUnitOfWork() }
            Container.pressureReportStore.register { reports }
            Container.migraineLogStore.useProduction()
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            Container.pressureReportReceiver.useProduction()
            Container.migraineSender.useProduction()
            Container.recentEntries.useProduction()
            Container.siriLogQueue.useProduction()
            Container.watchSiriIntentsClock.register { AnyClock(TestClock()) }
            Container.painLogger.useProduction()
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .gmt

            _ = try await Container.painLogger().log(.headache, locale: Locale(identifier: "en_US"), calendar: calendar) { _ in
                Issue.record("Nothing is repeated, so nothing is asked")
            }

            let entries = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            #expect(entries.map(\.kind) == [.headache])
        }
    }

    // As an entry still waiting in the log for the iPhone when the app was started again.
    @Test func aRepeatOfAnEntryInTheLogIsLoggedOnlyOnceThePersonSaysSo() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_435_840)
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now)
            Container.migraineLogClock.register { wallClock }
            Container.pressureReportStore.useProduction()
            Container.migraineLogStore.useProduction()
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            Container.pressureReportReceiver.useProduction()
            Container.migraineSender.useProduction()
            Container.recentEntries.useProduction()
            Container.siriLogQueue.useProduction()
            Container.watchSiriIntentsClock.register { AnyClock(TestClock()) }
            Container.painLogger.useProduction()
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .gmt
            let earlier = MigraineEntry(start: now.addingTimeInterval(-600), kind: .headache)
            try await Container.migraineLogStore().append(earlier).execute()
            let sut = Container.painLogger()
            var questions: [String] = []

            await #expect(throws: Declined.self) {
                try await sut.log(.headache, locale: Locale(identifier: "en_US"), calendar: calendar) { question in
                    questions.append(question)
                    throw Declined()
                }
            }
            let declined = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            let answer = try await sut.log(.headache, locale: Locale(identifier: "en_US"), calendar: calendar) { questions.append($0) }
            let confirmed = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

            #expect(questions == Array(repeating: "You logged a headache at 3:34\u{202F}PM. Log another?", count: 2))
            #expect(declined == [earlier])
            #expect(confirmed.count == 2)
            #expect(answer == "Logged a headache at 3:44\u{202F}PM. You can delete it in Headfront's History on your iPhone.")
        }
    }

    // As an entry logged on the screen that the iPhone has already, so the watch's log dropped it.
    @Test func aRepeatOfAnEntryTheScreenLoggedIsAskedAboutThoughTheLogNoLongerHoldsIt() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_435_840)
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now)
            Container.migraineLogClock.register { wallClock }
            Container.pressureReportStore.useProduction()
            Container.migraineLogStore.useProduction()
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            Container.pressureReportReceiver.useProduction()
            Container.migraineSender.useProduction()
            Container.recentEntries.useProduction()
            Container.siriLogQueue.useProduction()
            Container.watchSiriIntentsClock.register { AnyClock(TestClock()) }
            Container.painLogger.useProduction()
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .gmt
            let earlier = MigraineEntry(start: now.addingTimeInterval(-600), kind: .migraine)
            Container.recentEntries().update(with: .logged(earlier), at: earlier.start)
            var questions: [String] = []

            _ = try await Container.painLogger().log(.migraine, locale: Locale(identifier: "en_US"), calendar: calendar) { questions.append($0) }

            #expect(questions == ["You logged a migraine at 3:34\u{202F}PM. Log another?"])
        }
    }

    @Test(arguments: [(-600.0, -1_200.0), (-1_200, -600)])
    func ofARepeatInEachPlaceTheNewestIsNamed(inTheLog: TimeInterval, inTheRecord: TimeInterval) async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_435_840)
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now)
            Container.migraineLogClock.register { wallClock }
            Container.pressureReportStore.useProduction()
            Container.migraineLogStore.useProduction()
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            Container.pressureReportReceiver.useProduction()
            Container.migraineSender.useProduction()
            Container.recentEntries.useProduction()
            Container.siriLogQueue.useProduction()
            Container.watchSiriIntentsClock.register { AnyClock(TestClock()) }
            Container.painLogger.useProduction()
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .gmt
            try await Container.migraineLogStore().append(MigraineEntry(start: now.addingTimeInterval(inTheLog), kind: .backPain)).execute()
            Container.recentEntries().update(with: .logged(MigraineEntry(start: now.addingTimeInterval(inTheRecord), kind: .backPain)), at: now)
            var questions: [String] = []

            _ = try await Container.painLogger().log(.backPain, locale: Locale(identifier: "en_US"), calendar: calendar) { questions.append($0) }

            #expect(questions == ["You logged back pain at 3:34\u{202F}PM. Log another?"])
        }
    }

    @Test func whatSiriLogsIsInTheRecordTheScreenAsksFrom() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_435_840)
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now)
            Container.migraineLogClock.register { wallClock }
            Container.pressureReportStore.useProduction()
            Container.migraineLogStore.useProduction()
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            Container.pressureReportReceiver.useProduction()
            Container.migraineSender.useProduction()
            Container.recentEntries.useProduction()
            Container.siriLogQueue.useProduction()
            Container.watchSiriIntentsClock.register { AnyClock(TestClock()) }
            Container.painLogger.useProduction()
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .gmt

            _ = try await Container.painLogger().log(.headache, locale: Locale(identifier: "en_US"), calendar: calendar) { _ in }

            let actual = Container.recentEntries().newestRepeat(of: .headache, at: now)
            #expect(actual?.start == now)
        }
    }

    // The clock's sleeps end at once, so the limit passes while the look never answers; the sender's own
    // look, at the entry's start alone, does.
    @Test func aLogThatNeverAnswersTheLookHoldsUpNoSave() async throws {
        try await withTestContainer {
            let never = SingleValueSubject<[MigraineEntry]>()
            let now = Date(timeIntervalSince1970: 1_797_435_840)
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now)
            Container.migraineLogClock.register { wallClock }
            Container.pressureReportStore.useProduction()
            let log = MockMigraineLogStore()
            given(log)
                .entries(in: .any).willProduce { span in
                    span.duration == 0 ? DeferredTask { [] }.eraseToAnyUnitOfWork() : never.eraseToAnyUnitOfWork()
                }
                .append(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.migraineLogStore.register { log }
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            Container.pressureReportReceiver.useProduction()
            Container.migraineSender.useProduction()
            Container.recentEntries.useProduction()
            Container.siriLogQueue.useProduction()
            Container.watchSiriIntentsClock.register { AnyClock(ImmediateClock()) }
            Container.painLogger.useProduction()
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .gmt

            _ = try await Container.painLogger().log(.headache, locale: Locale(identifier: "en_US"), calendar: calendar) { _ in
                Issue.record("Nothing is repeated, so nothing is asked")
            }

            verify(log).append(.any).called(.once)
        }
    }

    // As before the watch is first unlocked after it starts, when the log can't be read either.
    @Test(arguments: [MigraineLogError.dataKeyUnavailable, .cannotOpenStore, .cannotSave, .missingDataKey])
    func aSaveThatFailsIsSaidAndLeavesNoTraceInTheRecord(error: MigraineLogError) async throws {
        await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_435_840)
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now)
            Container.migraineLogClock.register { wallClock }
            Container.pressureReportStore.useProduction()
            let log = MockMigraineLogStore()
            given(log)
                .entries(in: .any).willProduce { _ in DeferredTask { throw error }.eraseToAnyUnitOfWork() }
                .append(.any).willProduce { _ in DeferredTask { throw error }.eraseToAnyUnitOfWork() }
            Container.migraineLogStore.register { log }
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            Container.pressureReportReceiver.useProduction()
            Container.migraineSender.useProduction()
            Container.recentEntries.useProduction()
            Container.siriLogQueue.useProduction()
            Container.watchSiriIntentsClock.register { AnyClock(TestClock()) }
            Container.painLogger.useProduction()
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .gmt

            await #expect(throws: PainLogger.Failure.notSaved) {
                try await Container.painLogger().log(.migraine, locale: Locale(identifier: "en_US"), calendar: calendar) { _ in }
            }

            let recorded = Container.recentEntries().newestRepeat(of: .migraine, at: now)
            #expect(recorded == nil)
            verify(session).transferUserInfo(.any).called(.never)
        }
    }

    @Test func theFailuresSayWhatToDo() {
        let mainKindUnknown = "That wasn't logged, as Headfront can't tell which kind of pain you mean right now. "
            + "If your watch has just restarted, unlock it once. Then ask again and say the kind, such as a headache."
        let notSaved = "That wasn't logged. If your watch has just restarted, unlock it once and ask again. Otherwise, log it in Headfront."

        #expect(String(localized: PainLogger.Failure.mainKindUnknown.localizedStringResource) == mainKindUnknown)
        #expect(String(localized: PainLogger.Failure.notSaved.localizedStringResource) == notSaved)
    }

    @Test func anIntentCancelledBeforeTheSaveLogsNothing() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_435_840)
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now)
            Container.migraineLogClock.register { wallClock }
            Container.pressureReportStore.useProduction()
            Container.migraineLogStore.useProduction()
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            Container.pressureReportReceiver.useProduction()
            Container.migraineSender.useProduction()
            Container.recentEntries.useProduction()
            Container.siriLogQueue.useProduction()
            Container.watchSiriIntentsClock.register { AnyClock(TestClock()) }
            Container.painLogger.useProduction()
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .gmt
            let sut = Container.painLogger()

            let logging = Task { [calendar] in
                withUnsafeCurrentTask { $0?.cancel() }
                return try await sut.log(.migraine, locale: Locale(identifier: "en_US"), calendar: calendar) { _ in }
            }

            await #expect(throws: CancellationError.self) { try await logging.value }
            let entries = try await Container.migraineLogStore().entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            #expect(entries.isEmpty)
        }
    }

    @Test func anIntentCancelledDuringTheSaveStillSaysItIsLogged() async throws {
        try await withTestContainer {
            let saving = SingleValueSubject<Void>()
            let mayEnd = SingleValueSubject<Void>()
            let now = Date(timeIntervalSince1970: 1_797_435_840)
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now)
            Container.migraineLogClock.register { wallClock }
            Container.pressureReportStore.useProduction()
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
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            Container.pressureReportReceiver.useProduction()
            Container.migraineSender.useProduction()
            Container.recentEntries.useProduction()
            Container.siriLogQueue.useProduction()
            Container.watchSiriIntentsClock.register { AnyClock(TestClock()) }
            Container.painLogger.useProduction()
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .gmt
            let sut = Container.painLogger()

            let logging = Task { [calendar] in
                try await sut.log(.migraine, locale: Locale(identifier: "en_US"), calendar: calendar) { _ in }
            }
            try await saving.execute()
            logging.cancel()
            try mayEnd.send()
            let actual = try await logging.value

            #expect(actual.hasPrefix("Logged a migraine at "))
            verify(log).append(.any).called(.once)
        }
    }

    @Test func ofTwoRequestsAtOnceTheSecondIsAskedAbout() async throws {
        try await withTestContainer {
            let saving = SingleValueSubject<Void>()
            let mayEnd = SingleValueSubject<Void>()
            let kept = Mutex<[MigraineEntry]>([])
            let now = Date(timeIntervalSince1970: 1_797_435_840)
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now)
            Container.migraineLogClock.register { wallClock }
            Container.pressureReportStore.useProduction()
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
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            Container.pressureReportReceiver.useProduction()
            Container.migraineSender.useProduction()
            Container.recentEntries.useProduction()
            Container.siriLogQueue.useProduction()
            Container.watchSiriIntentsClock.register { AnyClock(TestClock()) }
            Container.painLogger.useProduction()
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .gmt
            // Two loggers, as each intent resolves its own.
            let firstLogger = Container.painLogger()
            let secondLogger = Container.painLogger()
            let asked = Mutex(0)
            let executor: QueueExecutor = .queue(label: "ofTwoRequestsAtOnceTheSecondIsAskedAbout")

            let first = Task { [calendar] in
                try await firstLogger.log(.backPain, locale: Locale(identifier: "en_US"), calendar: calendar) { _ in
                    Issue.record("The first repeats nothing")
                }
            }
            try await saving.execute()
            let second = Task(executorPreference: executor) { [calendar] in
                try await secondLogger.log(.backPain, locale: Locale(identifier: "en_US"), calendar: calendar) { _ in
                    asked.withLock { $0 += 1 }
                }
            }
            for _ in 0 ..< 100 {
                await Task(executorPreference: executor) {}.value
            }
            // The first's look; the second's waits its turn.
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
            Container.pressureReportStore.useProduction()
            Container.migraineLogStore.useProduction()
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            Container.pressureReportReceiver.useProduction()
            Container.migraineSender.useProduction()
            Container.recentEntries.useProduction()
            Container.siriLogQueue.useProduction()
            Container.watchSiriIntentsClock.register { AnyClock(TestClock()) }
            Container.painLogger.useProduction()
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .gmt
            let sut = Container.painLogger()
            try await Container.migraineLogStore().append(MigraineEntry(start: now, kind: .backPain)).execute()
            let asking = SingleValueSubject<Void>()
            let mayAnswer = SingleValueSubject<Void>()

            let unanswered = Task { [calendar] in
                try await sut.log(.backPain, locale: Locale(identifier: "en_US"), calendar: calendar) { _ in
                    try asking.send()
                    try await mayAnswer.execute()
                }
            }
            try await asking.execute()
            let actual = try await sut.log(.jointPain(nil), locale: Locale(identifier: "en_US"), calendar: calendar) { _ in }
            try mayAnswer.send(error: Declined())

            #expect(actual.hasPrefix("Logged joint pain at "))
            await #expect(throws: Declined.self) { try await unanswered.value }
        }
    }
}
