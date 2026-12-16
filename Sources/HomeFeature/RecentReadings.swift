import Afluent
import BarometerService
import Foundation
import os
import PressureHistory
import PressureTrend

// Only the weather source's readings count: they are sea-level pressure, which changes only with
// the weather. The phone's barometer reads the pressure at the phone's height, which changes by
// about a hectopascal for every 8 meters climbed, so stairs, lifts and driving would drown a front
// in it. Its readings still set the time the trend is for, as they arrive while the screen shows.
/// The readings the home screen works the trend out from: the newest reading, and the weather
/// source's from the span before it, those the screen read live and those read from the history.
struct RecentReadings: Sendable {
    private static let logger = Logger(subsystem: "HomeFeature", category: "RecentReadings")
    // PressureTendency measures from the newest weather reading, which may be up to half an hour
    // older than the newest reading of any source, and looks half an hour either side of the day
    // before it. So the oldest reading that can count is twenty-five hours before the newest of any
    // source. Measured from that one rather than from the newest weather reading, so the history,
    // read before the screen knows which weather reading is the newest, spans the same.
    /// How far back the trend reads: twenty-four hours, and twice the half hour PressureTendency
    /// allows either side of a time.
    static let span: TimeInterval = 25 * 60 * 60

    /// The newest reading, of any source: its time is the time the trend is for.
    let newest: PressureReading
    /// The weather source's readings from the span before ``newest``, in no set order.
    let weather: [PressureReading]
    /// How far reading the history has got.
    let history: HistoryRead

    /// The trend at ``newest``'s time, from the weather source's readings.
    var tendency: PressureTendency {
        PressureTendency(readings: weather, at: newest.timestamp)
    }

    /// Whether the history should be read now: it hasn't been, no read is running, and a read may
    /// still be tried.
    var needsHistory: Bool {
        if case .unread(let attemptsLeft) = history {
            return attemptsLeft > 0
        }
        return false
    }

    // A failed read is tried again once, at the next reading, which covers a store that was busy or
    // not yet unlocked for a moment. After that the trend stays unknown until the screen appears
    // again: a store that keeps failing would otherwise be asked, and decrypt a day of readings,
    // at every reading.
    /// The first reading the screen shows, before the history is read; a read failed then may be
    /// tried once more.
    init(_ first: PressureReading) {
        self.init(newest: first, readings: [first], history: .unread(attemptsLeft: 2))
    }

    private init(newest: PressureReading, readings: some Sequence<PressureReading>, history: HistoryRead) {
        let start = newest.timestamp.addingTimeInterval(-Self.span)
        self.newest = newest
        weather = readings.filter { $0.source == .weather && $0.timestamp >= start }
        self.history = history
    }

    // Readings older than the span can't be within half an hour of a day before the newest weather
    // reading, now or after any later reading, so dropping them changes no trend; it keeps the work
    // per reading from growing while the screen stays open.
    /// These readings with `reading` as the newest, less those taken further before it than the span.
    func adding(_ reading: PressureReading) -> RecentReadings {
        RecentReadings(newest: reading, readings: weather + [reading], history: history)
    }

    /// These readings with a read of the history started, which spends one attempt.
    func readingHistory() -> RecentReadings {
        guard case .unread(let attemptsLeft) = history else { return self }
        return RecentReadings(newest: newest, readings: weather, history: .reading(attemptsLeft: attemptsLeft - 1))
    }

    /// These readings with what a read of the history returned: its readings from the span, or, when
    /// `earlier` is `nil` because the read failed, none, with the history left unread.
    func merging(_ earlier: [PressureReading]?) -> RecentReadings {
        guard case .reading(let attemptsLeft) = history else { return self }
        guard let earlier else {
            return RecentReadings(newest: newest, readings: weather, history: .unread(attemptsLeft: attemptsLeft))
        }
        // A reading the screen saved before the read began comes back in it too; PressureTendency
        // counts readings taken at the same moment as one.
        return RecentReadings(newest: newest, readings: weather + earlier, history: .read)
    }

    /// The span of the history a read started at `reading` asks for: the span before it.
    static func historySpan(before reading: PressureReading) -> DateInterval {
        DateInterval(start: reading.timestamp.addingTimeInterval(-span), end: reading.timestamp)
    }

    // A history that can't be read is logged and counts as none: the screen still shows the
    // pressure, and says it can't tell the trend yet.
    /// The readings `read` returns, or `nil` when it fails or is cancelled.
    static func history(from read: any AsynchronousUnitOfWork<[PressureReading]>) async -> [PressureReading]? {
        do {
            return try await read.execute()
        } catch is CancellationError {
            logger.debug("Reading the history was cancelled")
        } catch let error as PressureHistoryError {
            // Payload-free, so it names the failure and carries nothing the person recorded.
            logger.error("Reading the history failed: \(String(describing: error), privacy: .public)")
        } catch {
            // The store throws nothing else, but an error of unknown shape could carry a value.
            logger.error("Reading the history failed: \(String(describing: error), privacy: .private)")
        }
        return nil
    }
}

extension RecentReadings {
    /// How far reading the history has got.
    enum HistoryRead: Equatable, Sendable {
        /// Not read: never asked for, or the last read failed. A read may be started while
        /// `attemptsLeft` is above zero.
        case unread(attemptsLeft: Int)
        /// A read is running; when it fails, `attemptsLeft` more may be started.
        case reading(attemptsLeft: Int)
        /// Read, and its readings merged in.
        case read
    }
}
