import Afluent
import AfluentTesting
import Clocks
import DependencyInjection
import Foundation
import MigraineLog
import Mockable
import Testing
import WatchTransfer

// The sender's work for a state started more than once, as the screen starts it when a sheet that covered
// it goes away. Set up as MigraineSenderTests.swift says.
@Suite(.timeLimit(.minutes(1)))
struct MigraineSenderRestartTests {
    @Test func undosWaitStartedAgainEndsTenSecondsAfterTheMigraineWasLogged() async throws {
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
            _ = await sut.next(after: .saving(entry))
            let covered = Task { await sut.next(after: .logged(entry)) }
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(5))
            await clock.advance(by: .seconds(6))
            covered.cancel()
            let actualWhileCovered = await covered.value
            let waiting = Task { await sut.next(after: .logged(entry)) }
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(5))
            await clock.advance(by: .milliseconds(3_999))
            let stillWaiting = (try? await clock.checkSuspension()) == nil
            await clock.advance(by: .milliseconds(1))
            let actual = await waiting.value

            #expect(actualWhileCovered == nil)
            #expect(stillWaiting)
            #expect(actual == expected)
            verify(session).transferUserInfo(.any).called(.never)
        }
    }

    // The screen starts the wait when it next updates, which can be a while after the save.
    @Test func undosTimeRunsFromTheSaveRatherThanFromItsWait() async throws {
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
            _ = await sut.next(after: .saving(entry))
            await clock.advance(by: .seconds(4))
            let waiting = Task { await sut.next(after: .logged(entry)) }
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(5))
            await clock.advance(by: .seconds(6))
            let actual = await waiting.value

            #expect(actual == expected)
        }
    }

    @Test func undosWaitStartedAgainOnceItsTimePassedEndsAtOnce() async {
        await withTestContainer {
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
            _ = await sut.next(after: .saving(entry))
            await clock.advance(by: .seconds(11))
            let actual = await sut.next(after: .logged(entry))

            #expect(actual == expected)
        }
    }

    // SwiftUI makes the screen again as it likes, and each one resolves the sender.
    @Test func aScreenMadeAgainKeepsUndosTime() async throws {
        try await withTestContainer {
            Container.migraineSender.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineLogClock.register { MockWallClock() }
            let clock = TestClock()
            // Each AnyClock counts its moments from when it was made.
            Container.watchTransferClock.register { AnyClock(clock) }
            let session = MockWatchSession()
            Container.watchSession.register { session }
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
            let expected = WatchLogState.kept(entry)

            _ = await Container.migraineSender().next(after: .saving(entry))
            await clock.advance(by: .seconds(6))
            let waiting = Task { await Container.migraineSender().next(after: .logged(entry)) }
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(5))
            await clock.advance(by: .seconds(4))
            let actual = await waiting.value

            #expect(actual == expected)
        }
    }

    @Test func theNextMigraineHasTenSecondsOfItsOwn() async throws {
        try await withTestContainer {
            Container.migraineSender.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineLogClock.register { MockWallClock() }
            let clock = TestClock()
            Container.watchTransferClock.register { AnyClock(clock) }
            let session = MockWatchSession()
            Container.watchSession.register { session }
            let first = MigraineEntry(start: Date(timeIntervalSince1970: 1))
            let second = MigraineEntry(start: Date(timeIntervalSince1970: 2))
            let expected = WatchLogState.kept(second)

            let sut = Container.migraineSender()
            _ = await sut.next(after: .saving(first))
            await clock.advance(by: .seconds(8))
            _ = await sut.next(after: .saving(second))
            let waiting = Task { await sut.next(after: .logged(second)) }
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(5))
            await clock.advance(by: .milliseconds(9_999))
            let stillWaiting = (try? await clock.checkSuspension()) == nil
            await clock.advance(by: .milliseconds(1))
            let actual = await waiting.value

            #expect(stillWaiting)
            #expect(actual == expected)
        }
    }

    @Test func undoAfterItsWaitStartedAgainKeepsTheMigraineOffThePhone() async throws {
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
            let expected = WatchLogState.removed(entry)

            let sut = Container.migraineSender()
            _ = await sut.next(after: .saving(entry))
            let covered = Task { await sut.next(after: .logged(entry)) }
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(5))
            covered.cancel()
            _ = await covered.value
            let waiting = Task { await sut.next(after: .logged(entry)) }
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(5))
            waiting.cancel()
            let actualWait = await waiting.value
            let actual = await sut.next(after: .removing(entry))
            await clock.advance(by: .seconds(60))

            #expect(actualWait == nil)
            #expect(actual == expected)
            verify(session).transferUserInfo(.any).called(.never)
        }
    }

    @Test func aKeptMigraineWhoseWorkStartsAgainIsSentOnce() async {
        await withTestContainer {
            Container.migraineSender.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineLogClock.register { MockWallClock() }
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))

            let sut = Container.migraineSender()
            _ = await sut.next(after: .kept(entry))
            _ = await sut.next(after: .kept(entry))

            verify(session).transferUserInfo(.any).called(.once)
        }
    }

    @Test func theNextKeptMigraineIsSentToo() async {
        await withTestContainer {
            Container.migraineSender.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineLogClock.register { MockWallClock() }
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let first = MigraineEntry(start: Date(timeIntervalSince1970: 1))
            let second = MigraineEntry(start: Date(timeIntervalSince1970: 2))

            let sut = Container.migraineSender()
            _ = await sut.next(after: .kept(first))
            _ = await sut.next(after: .kept(second))

            verify(session).transferUserInfo(.value(first.userInfo)).called(.once)
            verify(session).transferUserInfo(.value(second.userInfo)).called(.once)
        }
    }

    @Test func aKeptMigraineThatCouldNotBeSentIsSentAgainWhenItsWorkStartsAgain() async {
        await withTestContainer {
            Container.migraineSender.useProduction()
            Container.pressureReportReceiver.useProduction()
            Container.migraineLogStore.useProduction()
            Container.migraineLogClock.register { MockWallClock() }
            Container.watchTransferClock.register { AnyClock(TestClock()) }
            let session = MockWatchSession()
            given(session).transferUserInfo(.any).willProduce { _ in DeferredTask { throw WatchSessionError.notActivated }.eraseToAnyUnitOfWork() }
            Container.watchSession.register { session }
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))

            let sut = Container.migraineSender()
            _ = await sut.next(after: .kept(entry))
            _ = await sut.next(after: .kept(entry))

            verify(session).transferUserInfo(.value(entry.userInfo)).called(2)
        }
    }
}
