import Afluent
import DependencyInjection
import Foundation
import MigraineLog
import Mockable
import Synchronization
import Testing
import WatchMovement
import WatchTransfer

// The iPhone's receiver of the watch's movement against the real store, kept in memory, or a mocked one
// where a test steers a failure.
@Suite(.timeLimit(.minutes(1)))
struct MovementHourReceiverTests {
    // Sent again an hour later, as a transfer that was cut short is: each hour keeps when it first arrived.
    @Test func theSameHoursSentTwiceAreKeptOnceAsFirstReceived() async throws {
        try await withTestContainer {
            Container.movementHourReceiver.useProduction()
            Container.movementHourStore.useProduction()
            let start = Date(timeIntervalSince1970: 1_797_379_200)
            let arrival = start.addingTimeInterval(24 * 3_600)
            let now = Mutex(arrival)
            let clock = MockWallClock()
            given(clock).now.willProduce { now.withLock { $0 } }
            Container.migraineLogClock.register { clock }
            let hours = [
                MovementHour(start: start, recordedSeconds: 3_600, meanMovement: 24.5, stillMinutes: 12, isWorn: true),
                MovementHour(start: start.addingTimeInterval(3_600), recordedSeconds: 3_600, meanMovement: 3, stillMinutes: 50, isWorn: true)
            ]
            let expected = hours.map { ReceivedMovementHour(hour: $0, receivedAt: arrival) }

            let sut = Container.movementHourReceiver()
            await sut.receive(MovementHourBatch(hours: hours))
            now.withLock { $0 += 3_600 }
            await sut.receive(MovementHourBatch(hours: hours))
            let actual = try await Container.movementHourStore().hours(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

            #expect(actual == expected)
        }
    }

    // The store keeps what it couldn't write itself, so the receiver tries once and goes on.
    @Test(arguments: [MovementHourStoreError.cannotRead, .cannotSave, .dataKeyUnavailable])
    func aStoreThatFailsEndsTheReceiptWithoutAnotherTry(failure: MovementHourStoreError) async {
        await withTestContainer {
            Container.movementHourReceiver.useProduction()
            let store = MockMovementHourStore()
            given(store).keep(.any).willProduce { _ in DeferredTask { throw failure }.eraseToAnyUnitOfWork() }
            Container.movementHourStore.register { store }
            let arrival = Date(timeIntervalSince1970: 1_797_400_000)
            let clock = MockWallClock()
            given(clock).now.willReturn(arrival)
            Container.migraineLogClock.register { clock }
            let hour = MovementHour(
                start: Date(timeIntervalSince1970: 1_797_379_200),
                recordedSeconds: 60,
                meanMovement: 1,
                stillMinutes: 1,
                isWorn: true
            )

            let sut = Container.movementHourReceiver()
            await sut.receive(MovementHourBatch(hours: [hour]))

            verify(store).keep(.value([ReceivedMovementHour(hour: hour, receivedAt: arrival)])).called(.once)
        }
    }
}
