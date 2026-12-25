import Afluent
import DependencyInjection
import MigraineLog
import Mockable
import os
import WatchMovement

/// The iPhone's side of the watch's movement: each hour is kept in the movement store once, however
/// often it arrives.
@Mockable
public protocol MovementHourReceiver: Sendable {
    /// Keeps `batch`'s hours in the store as received now, which keeps an hour that arrives again once.
    ///
    /// When the store can't write them for now, the failure is logged, and the store keeps them in
    /// memory for its next write.
    ///
    /// - Parameter batch: The hours that arrived from the watch.
    func receive(_ batch: MovementHourBatch) async
}

struct _MovementHourReceiver: MovementHourReceiver {
    private static let logger = Logger(subsystem: "WatchTransfer", category: "MovementHourReceiver")
    @ConstructorInjected(Container.movementHourStore) private var store: MovementHourStore
    // The app's one clock of dates, which lives beside the log it was first made for.
    @ConstructorInjected(Container.migraineLogClock) private var clock: WallClock

    func receive(_ batch: MovementHourBatch) async {
        let now = clock.now
        do {
            try await store.keep(batch.hours.map { ReceivedMovementHour(hour: $0, receivedAt: now) }).execute()
        } catch is CancellationError {
            Self.logger.debug("Keeping records from the watch was cancelled")
        } catch let error as MovementHourStoreError {
            // Payload-free, so it names the failure and carries nothing of the hour.
            Self.logger.error("Keeping records from the watch failed: \(String(describing: error), privacy: .public)")
        } catch {
            // The store throws nothing else, but an error of unknown shape could carry a value.
            Self.logger.error("Keeping records from the watch failed: \(String(describing: error), privacy: .private)")
        }
    }
}

extension Container {
    // Unique: the receiver holds nothing of its own; the store it keeps the hours in is cached.
    /// The iPhone's side of the watch's movement.
    public static let movementHourReceiver = Factory { _MovementHourReceiver() as MovementHourReceiver }
}
