import Afluent
import AfluentTesting
import Clocks
import DependencyInjection
import Foundation
import MigraineLog
import Mockable
import Testing
@testable import MigraineLogging

// The look through the log before a save. The log is real and in memory except where its reads are
// steered. 2026-12-15T15:42Z is 1_797_349_320.
@Suite(.timeLimit(.minutes(1)))
struct RepeatLookupTests {
    @Test func anEntryOfTheKindWithinTwoHoursEitherSideIsARepeat() async throws {
        for offset in [-7_200.0, -60, 0, 60, 7_200] {
            try await withTestContainer {
                Container.migraineLogStore.useProduction()
                let log = Container.migraineLogStore()
                let start = Date(timeIntervalSince1970: 1_797_349_320)
                let expected = MigraineEntry(start: start.addingTimeInterval(offset))
                try await log.append(expected).execute()

                let actual = await RepeatLookup.newestRepeat(
                    of: MigraineEntry(start: start), in: log, within: .seconds(1), clock: AnyClock(TestClock())
                )

                #expect(actual == expected)
            }
        }
    }

    @Test func anEntryFurtherAwayOrOfAnotherKindIsNoRepeat() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let log = Container.migraineLogStore()
            let start = Date(timeIntervalSince1970: 1_797_349_320)
            try await log.append(MigraineEntry(start: start.addingTimeInterval(-7_201))).execute()
            try await log.append(MigraineEntry(start: start.addingTimeInterval(7_201))).execute()
            try await log.append(MigraineEntry(start: start, kind: .headache)).execute()

            let actual = await RepeatLookup.newestRepeat(
                of: MigraineEntry(start: start), in: log, within: .seconds(1), clock: AnyClock(TestClock())
            )

            #expect(actual == nil)
        }
    }

    @Test func ofTwoRepeatsTheNewestIsGiven() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let log = Container.migraineLogStore()
            let start = Date(timeIntervalSince1970: 1_797_349_320)
            let expected = MigraineEntry(start: start.addingTimeInterval(-60))
            try await log.append(MigraineEntry(start: start.addingTimeInterval(-3_600))).execute()
            try await log.append(expected).execute()

            let actual = await RepeatLookup.newestRepeat(
                of: MigraineEntry(start: start), in: log, within: .seconds(1), clock: AnyClock(TestClock())
            )

            #expect(actual == expected)
        }
    }

    @Test func aLogThatCannotBeReadHoldsNoRepeat() async {
        let log = MockMigraineLogStore()
        given(log).entries(in: .any).willProduce { _ in
            DeferredTask { throw MigraineLogError.dataKeyUnavailable }.eraseToAnyUnitOfWork()
        }

        let actual = await RepeatLookup.newestRepeat(
            of: MigraineEntry(start: .now), in: log, within: .seconds(1), clock: AnyClock(TestClock())
        )

        #expect(actual == nil)
    }

    // The clock's sleeps end at once, so the limit passes while the read never answers.
    @Test func aLogThatNeverAnswersHoldsNoRepeatOnceTheTimeIsUp() async {
        let never = SingleValueSubject<[MigraineEntry]>()
        let log = MockMigraineLogStore()
        given(log).entries(in: .any).willProduce { _ in never.eraseToAnyUnitOfWork() }

        let actual = await RepeatLookup.newestRepeat(
            of: MigraineEntry(start: .now), in: log, within: .seconds(1), clock: AnyClock(ImmediateClock())
        )

        #expect(actual == nil)
    }

    @Test func theLogIsWaitedForAsLongAsTheCallerSays() async throws {
        let never = SingleValueSubject<[MigraineEntry]>()
        let log = MockMigraineLogStore()
        given(log).entries(in: .any).willProduce { _ in never.eraseToAnyUnitOfWork() }
        let clock = TestClock()

        let looking = Task {
            await RepeatLookup.newestRepeat(of: MigraineEntry(start: .now), in: log, within: .seconds(3), clock: AnyClock(clock))
        }
        try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(30))
        await clock.advance(by: .milliseconds(2_999))
        let isWaiting = (try? await clock.checkSuspension()) == nil
        await clock.advance(by: .milliseconds(1))
        let actual = await looking.value

        #expect(isWaiting)
        #expect(actual == nil)
    }
}
