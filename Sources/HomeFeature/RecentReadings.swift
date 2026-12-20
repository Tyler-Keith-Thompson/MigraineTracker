import Afluent
import BarometerService
import Foundation
import os
import PressureHistory
import PressureTrend

// Only the weather source's readings count toward the trend: they are sea-level pressure, which
// changes only with the weather. The phone's barometer reads the pressure at the phone's height,
// which changes by about a hectopascal for every 8 meters climbed, so stairs, lifts and driving
// would drown a front in it. Its readings still set the time the trend is for, as they arrive while
// the screen shows, and the newest is shown as the pressure where the person is.
/// The readings the home screen shows and works the trend out from: the newest reading, the
/// barometer's newest, and the weather source's from the span before the newest, those the weather
/// fill stored while the screen showed and those read from the history.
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
    /// The barometer's newest reading, if it has given one.
    let barometer: PressureReading?
    /// The weather source's readings from the span before ``newest``, in no set order.
    let weather: [PressureReading]
    /// How far reading the history has got.
    let history: HistoryRead

    /// What the screen shows: the weather source's newest reading, with the barometer's when there
    /// is one, or, until the weather source has given one, the barometer's.
    ///
    /// Of the weather readings of the newest hour, the one no other supersedes: the estimate of the
    /// hour in progress until the hour's settled reading arrives, the latest estimate of several.
    var shown: ShownPressure {
        // `newest` is never dropped from the span, so with no weather reading in it, it is the
        // barometer's.
        guard let latest = weather.removingSuperseded().max(by: { $0.timestamp < $1.timestamp }) else { return .barometer(newest) }
        return .weather(latest, barometer: barometer)
    }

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
        self.init(
            newest: first,
            barometer: first.source == .barometer ? first : nil,
            readings: [first],
            history: .unread(attemptsLeft: 2)
        )
    }

    /// The weather readings a read of the history returned when the barometer gave no reading, its
    /// newest the newest reading; `nil` when there are none.
    init?(read: [PressureReading]) {
        let weather = read.filter { $0.source == .weather }
        guard let latest = weather.max(by: { $0.timestamp < $1.timestamp }) else { return nil }
        self.init(newest: latest, barometer: nil, readings: weather, history: .read)
    }

    /// The first readings the weather fill stored while the screen showed, before the barometer's
    /// first reading and the history; `nil` when there are none.
    init?(stored: [PressureReading]) {
        guard let latest = stored.max(by: { $0.timestamp < $1.timestamp }) else { return nil }
        self.init(newest: latest, barometer: nil, readings: stored, history: .unread(attemptsLeft: 2))
    }

    private init(newest: PressureReading, barometer: PressureReading?, readings: some Sequence<PressureReading>, history: HistoryRead) {
        let start = newest.timestamp.addingTimeInterval(-Self.span)
        self.newest = newest
        self.barometer = barometer
        weather = readings.filter { $0.source == .weather && $0.timestamp >= start }
        self.history = history
    }

    // Readings older than the span can't be within half an hour of a day before the newest weather
    // reading, now or after any later reading, so dropping them changes no trend; it keeps the work
    // per reading from growing while the screen stays open.
    /// These readings with `reading` as the newest, less those taken further before it than the span.
    func adding(_ reading: PressureReading) -> RecentReadings {
        RecentReadings(
            newest: reading,
            barometer: reading.source == .barometer ? reading : barometer,
            readings: weather + [reading],
            history: history
        )
    }

    // The fill stores whole hours, up to the current one, so its readings are usually older than
    // the barometer's newest; the newest stays the later of the two.
    /// These readings with the weather readings the fill stored, the newest of them the newest
    /// reading when it is later than ``newest``.
    func adding(stored: [PressureReading]) -> RecentReadings {
        let latest = stored.max(by: { $0.timestamp < $1.timestamp })
        let newest = latest.map { $0.timestamp > self.newest.timestamp ? $0 : self.newest } ?? self.newest
        return RecentReadings(newest: newest, barometer: barometer, readings: weather + stored, history: history)
    }

    /// These readings with a read of the history started, which spends one attempt.
    func readingHistory() -> RecentReadings {
        guard case .unread(let attemptsLeft) = history else { return self }
        return RecentReadings(newest: newest, barometer: barometer, readings: weather, history: .reading(attemptsLeft: attemptsLeft - 1))
    }

    /// These readings with what a read of the history returned: its readings from the span, or, when
    /// `earlier` is `nil` because the read failed, none, with the history left unread.
    func merging(_ earlier: [PressureReading]?) -> RecentReadings {
        guard case .reading(let attemptsLeft) = history else { return self }
        guard let earlier else {
            return RecentReadings(newest: newest, barometer: barometer, readings: weather, history: .unread(attemptsLeft: attemptsLeft))
        }
        // A reading the screen saved before the read began comes back in it too; PressureTendency
        // counts readings taken at the same moment as one.
        return RecentReadings(newest: newest, barometer: barometer, readings: weather + earlier, history: .read)
    }

    /// The span of the history a read started at `time` asks for: the span before it.
    static func historySpan(before time: Date) -> DateInterval {
        DateInterval(start: time.addingTimeInterval(-span), end: time)
    }

    // A history that can't be read is logged and counts as none: the screen still shows the
    // pressure, and says it can't tell the trend yet. One sealed under a key this device doesn't hold
    // is told apart, as the screen may offer to start a new history over it.
    /// What `read` answers: its readings, or that it failed or was cancelled, and why.
    static func history(from read: any AsynchronousUnitOfWork<[PressureReading]>) async -> HistoryAnswer {
        do {
            return .read(try await read.execute())
        } catch is CancellationError {
            logger.debug("Reading the history was cancelled")
        } catch let error as PressureHistoryError {
            // Payload-free, so it names the failure and carries nothing the person recorded.
            logger.error("Reading the history failed: \(String(describing: error), privacy: .public)")
            if error == .missingDataKey || error == .wrongDataKey {
                return .sealedUnderMissingKey
            }
        } catch {
            // The store throws nothing else, but an error of unknown shape could carry a value.
            logger.error("Reading the history failed: \(String(describing: error), privacy: .private)")
        }
        return .failed
    }
}

extension RecentReadings {
    /// What a read of the history answered.
    enum HistoryAnswer: Equatable, Sendable {
        /// Its readings.
        case read([PressureReading])
        /// It failed, or was cancelled.
        case failed
        /// It failed because the history holds records sealed under a key this device doesn't hold.
        case sealedUnderMissingKey

        /// The readings, or nil when the read failed.
        var readings: [PressureReading]? {
            guard case .read(let readings) = self else { return nil }
            return readings
        }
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
