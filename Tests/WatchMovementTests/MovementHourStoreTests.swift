import Afluent
import DependencyInjection
import Foundation
import MigraineLog
import Mockable
import Synchronization
import Testing
import WatchMovement

// The store kept in memory, as every module gets it until the app registers the file store, with the
// clock mocked. Hours count from 2026-12-16 00:00 UTC.
@Suite(.timeLimit(.minutes(1)))
struct MovementHourStoreTests {
    @Test func hoursKeptAreReadBackEarliestFirst() async throws {
        try await withTestContainer {
            Container.movementHourStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let clock = MockWallClock()
            given(clock).now.willReturn(midnight.addingTimeInterval(24 * 3_600))
            Container.migraineLogClock.register { clock }
            let first = ReceivedMovementHour(
                hour: MovementHour(start: midnight, recordedSeconds: 3_600, meanMovement: 24.1, stillMinutes: 12, isWorn: true),
                receivedAt: midnight.addingTimeInterval(9 * 3_600 + 0.25)
            )
            let second = ReceivedMovementHour(
                hour: MovementHour(
                    start: midnight.addingTimeInterval(3_600), recordedSeconds: 1_800, meanMovement: 0, stillMinutes: 30, isWorn: false
                ),
                receivedAt: midnight.addingTimeInterval(8 * 3_600)
            )
            let expected = [first, second]

            let sut = Container.movementHourStore()
            try await sut.keep([second]).execute()
            try await sut.keep([first]).execute()
            let actual = try await Container.movementHourStore().hours(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

            #expect(actual == expected)
        }
    }

    @Test func aReadGivesTheHoursThatStartInItsIntervalItsEndLeftOut() async throws {
        try await withTestContainer {
            Container.movementHourStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let clock = MockWallClock()
            given(clock).now.willReturn(midnight.addingTimeInterval(24 * 3_600))
            Container.migraineLogClock.register { clock }
            let hours = (0 ..< 4).map { hour in
                ReceivedMovementHour(
                    hour: MovementHour(
                        start: midnight.addingTimeInterval(Double(hour) * 3_600), recordedSeconds: 3_600, meanMovement: 20, stillMinutes: 5,
                        isWorn: true
                    ),
                    receivedAt: midnight.addingTimeInterval(20 * 3_600)
                )
            }
            let expected = Array(hours[1 ... 2])

            let sut = Container.movementHourStore()
            try await sut.keep(hours).execute()
            let actual = try await sut.hours(in: DateInterval(start: hours[1].hour.start, end: hours[3].hour.start)).execute()

            #expect(actual == expected)
        }
    }

    // The same hour with 1,200 seconds recorded, 3,000, 3,000 again with other figures, and 600: the first
    // with the most stands, whether the others come together with it or after, and so does when it arrived:
    // hour 1, not the first copy's 0 nor the later ones' 2 and 3.
    @Test(arguments: [true, false])
    func anHourKeptTwiceIsKeptOnceTheOneWithMoreRecordedStanding(together: Bool) async throws {
        try await withTestContainer {
            Container.movementHourStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let clock = MockWallClock()
            given(clock).now.willReturn(midnight.addingTimeInterval(24 * 3_600))
            Container.migraineLogClock.register { clock }
            let copies = [(1_200, 10.0), (3_000, 20), (3_000, 30), (600, 40)].enumerated().map { index, copy in
                ReceivedMovementHour(
                    hour: MovementHour(start: midnight, recordedSeconds: copy.0, meanMovement: copy.1, stillMinutes: 5, isWorn: true),
                    receivedAt: midnight.addingTimeInterval(Double(index) * 3_600)
                )
            }
            let expected = [copies[1]]

            let sut = Container.movementHourStore()
            for hours in together ? [copies] : copies.map({ [$0] }) {
                try await sut.keep(hours).execute()
            }
            let actual = try await sut.hours(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

            #expect(actual == expected)
        }
    }

    // 400 days are 34,560,000 seconds: an hour that began just that long ago is kept, and one a second
    // longer ago isn't, given now or kept before, however lately it arrived.
    @Test func anHourIsKeptForFourHundredDays() async throws {
        try await withTestContainer {
            Container.movementHourStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            func received(_ hour: Double) -> ReceivedMovementHour {
                ReceivedMovementHour(
                    hour: MovementHour(
                        start: midnight.addingTimeInterval(hour * 3_600), recordedSeconds: 3_600, meanMovement: 20, stillMinutes: 5, isWorn: true
                    ),
                    receivedAt: midnight.addingTimeInterval(34_560_000)
                )
            }
            let now = Mutex(midnight.addingTimeInterval(34_560_000))
            let clock = MockWallClock()
            given(clock).now.willProduce { now.withLock { $0 } }
            Container.migraineLogClock.register { clock }
            let everything = DateInterval(start: .distantPast, end: .distantFuture)

            let sut = Container.movementHourStore()
            try await sut.keep([received(-1), received(0)]).execute()
            let actualAtTheLimit = try await sut.hours(in: everything).execute()
            now.withLock { $0 += 1 }
            try await sut.keep([received(1)]).execute()
            let actualPastIt = try await sut.hours(in: everything).execute()

            #expect(actualAtTheLimit == [received(0)])
            #expect(actualPastIt == [received(1)])
        }
    }

    @Test func theRevisionCountsTheKeepsFinishedAndNoRead() async throws {
        try await withTestContainer {
            Container.movementHourStore.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let clock = MockWallClock()
            given(clock).now.willReturn(midnight.addingTimeInterval(24 * 3_600))
            Container.migraineLogClock.register { clock }
            let hour = ReceivedMovementHour(
                hour: MovementHour(start: midnight, recordedSeconds: 3_600, meanMovement: 20, stillMinutes: 5, isWorn: true),
                receivedAt: midnight.addingTimeInterval(7_200)
            )
            let expected = [0, 0, 1, 1, 2]

            let sut = Container.movementHourStore()
            var actual = [sut.revision]
            let keeping = sut.keep([hour])
            actual.append(sut.revision)
            try await keeping.execute()
            actual.append(sut.revision)
            _ = try await sut.hours(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            actual.append(sut.revision)
            try await sut.keep([]).execute()
            actual.append(sut.revision)

            #expect(actual == expected)
        }
    }

    // Everywhere but on the watch, whose recorder is Core Motion's own.
    #if !os(watchOS)
    @Test func aDeviceThatCantRecordHasNoMovement() async throws {
        try await withTestContainer {
            Container.movementSensor.useProduction()

            let start = Date(timeIntervalSince1970: 1_797_379_200)

            let sut = Container.movementSensor()
            let actual = try await sut.movement(
                from: start, to: start.addingTimeInterval(300), addedTo: MovementAccumulator(hourStarting: start)
            ).execute()

            #expect(!sut.isAvailable)
            #expect(actual.hour == nil)
        }
    }
    #endif
}
