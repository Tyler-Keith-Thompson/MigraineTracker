import Afluent
import Foundation
import Synchronization

// Apart from the WatchConnectivity conformer, which the Mac can't build, so the Mac tests reach it,
// as ActivationGate is. The one reader of a stream asks for the next element only once it is done with
// the last, so its asking says the last was dealt with, and no reader needs to report anything. Each
// delivery is numbered as it arrives, so one the newest replaced unread counts as dealt with once the
// newest is.
/// What the other device delivered, waiting for its one reader, and whether the reader has dealt with
/// all of it.
package final class DeliveryQueue: Sendable {
    /// Which deliveries wait for the reader.
    package enum Keeping: Sendable {
        /// Every one, in the order they arrived.
        case every
        /// The newest alone, in place of any before it.
        case newest
    }

    private struct Delivery: Sendable {
        let number: Int
        let contents: [String: Data]
    }

    /// The deliveries, for one reader for as long as the app runs: cancelling the task that reads them
    /// ends them for good.
    package let deliveries: AsyncStream<[String: Data]>
    private let waiting: AsyncStream<Delivery>.Continuation
    /// How many deliveries have arrived.
    private let arrived = Mutex(0)
    /// The number of the last delivery the reader dealt with.
    private let handledNumber: CurrentValueSubject<Int>

    /// An empty queue that keeps the deliveries `keeping` says.
    ///
    /// - Parameter keeping: Which deliveries wait for the reader.
    package init(keeping: Keeping) {
        let policy: AsyncStream<Delivery>.Continuation.BufferingPolicy = switch keeping {
        case .every: .unbounded
        case .newest: .bufferingNewest(1)
        }
        let (stream, waiting) = AsyncStream.makeStream(of: Delivery.self, bufferingPolicy: policy)
        let handledNumber = CurrentValueSubject(0)
        // The delivery the reader was last given.
        let given = Atomic(0)
        self.waiting = waiting
        self.handledNumber = handledNumber
        deliveries = AsyncStream(unfolding: {
            handledNumber.send(given.load(ordering: .relaxed))
            for await delivery in stream {
                given.store(delivery.number, ordering: .relaxed)
                return delivery.contents
            }
            return nil
        })
    }

    /// Adds `contents` for the reader.
    ///
    /// - Parameter contents: What the other device delivered.
    package func deliver(_ contents: [String: Data]) {
        // Yielded under the lock, so the deliveries wait in the order of their numbers.
        arrived.withLock { arrived in
            arrived += 1
            waiting.yield(Delivery(number: arrived, contents: contents))
        }
    }

    /// Work that waits until the reader has dealt with every delivery that arrived before the work
    /// ran.
    ///
    /// - Returns: Work that ends then, at once when nothing waits, and throws `CancellationError` when
    ///   it was cancelled.
    package func handled() -> some AsynchronousUnitOfWork<Void> {
        DeferredTask { [self] in
            let newest = arrived.withLock { $0 }
            for try await number in handledNumber where number >= newest {
                return
            }
            throw CancellationError()
        }
    }
}
