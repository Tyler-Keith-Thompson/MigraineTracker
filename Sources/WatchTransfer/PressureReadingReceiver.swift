import Afluent
import BarometerService
import DependencyInjection
import Foundation
import Mockable
import os
import PressureHistory

/// The iPhone's side of the watch barometer's readings: each one is kept in the pressure history
/// once, however often it arrives.
@Mockable
public protocol PressureReadingReceiver: Sendable {
    /// Keeps each of `batch`'s readings that the pressure history doesn't hold already.
    ///
    /// The history is read over the batch's span to find the readings it holds; a reading it holds
    /// is one equal to it, taken by the barometer at the same moment with the same pressure. When
    /// the history can't be read or written, the failure is logged and the batch is dropped, since
    /// the watch keeps no copy to send again.
    ///
    /// - Parameter batch: The readings that arrived from the watch.
    func receive(_ batch: PressureReadingBatch) async
}

// The watch barometer's readings go into the barometer's series, the one the iPhone's own barometer
// fills: both read the pressure on the person's body where they are, which is what that series is
// (charter D1), and the history keeps at most one reading a minute of it whichever device took it
// (D10). They carry no mark of the device: nothing reads one, the history's sealed layout has no room
// for it, and the hourly values the model learns from mix the two anyway. Rejected: a third source
// (D1 keeps two series), and a device on each reading, which no chart or the training set reads.
//
// Kept once by looking in the history rather than by an identifier remembered on the side, as the
// migraines are: a reading's pressure and time already tell it apart, a batch spans minutes of one
// hour or two, so the read is small, and a copy that got in anyway would be thinned by the history's
// compaction, which keeps one reading of the barometer's each minute.
struct _PressureReadingReceiver: PressureReadingReceiver {
    private static let logger = Logger(subsystem: "WatchTransfer", category: "PressureReadingReceiver")
    @ConstructorInjected(Container.pressureHistoryStore) private var history: PressureHistoryStore

    func receive(_ batch: PressureReadingBatch) async {
        guard let span = batch.span else { return }
        do {
            let held = Set(try await history.readings(in: span).execute())
            var unheld = batch.readings.filter { !held.contains($0) }
            unheld.removeDuplicates()
            guard !unheld.isEmpty else {
                Self.logger.debug("Readings from the watch arrived again")
                return
            }
            try await history.append(unheld).execute()
        } catch is CancellationError {
            Self.logger.debug("Keeping readings from the watch was cancelled")
        } catch let error as PressureHistoryError {
            // Payload-free, so it names the failure and carries no reading.
            Self.logger.error("Keeping readings from the watch failed: \(String(describing: error), privacy: .public)")
        } catch {
            // The store throws nothing else, but an error of unknown shape could carry a value.
            Self.logger.error("Keeping readings from the watch failed: \(String(describing: error), privacy: .private)")
        }
    }
}

extension PressureReadingBatch {
    /// The span from the batch's earliest reading to its latest, or nil when it holds none.
    fileprivate var span: DateInterval? {
        let times = readings.map(\.timestamp)
        guard let earliest = times.min(), let latest = times.max() else { return nil }
        return DateInterval(start: earliest, end: latest)
    }
}

extension [PressureReading] {
    /// Removes every reading equal to one before it, keeping the order of the rest.
    fileprivate mutating func removeDuplicates() {
        var seen: Set<PressureReading> = []
        self = filter { seen.insert($0).inserted }
    }
}

extension Container {
    // Unique: the receiver holds nothing of its own; the history it keeps the readings in is cached.
    /// The iPhone's side of the watch barometer's readings.
    public static let pressureReadingReceiver = Factory { _PressureReadingReceiver() as PressureReadingReceiver }
}
