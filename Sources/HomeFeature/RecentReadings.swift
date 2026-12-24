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
struct RecentReadings: Equatable, Sendable {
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
    /// The weather source's readings from the span before ``newest``, in no set order: those of
    /// this appearance, and until the history answers, those an earlier screen kept.
    var weather: [PressureReading] { live + carried }
    /// How far reading the history has got.
    let history: HistoryRead
    // Whole-store, since the store counts no other way: the screen's own barometer readings advance
    // it too, which `recording(_:)` accounts for, as they never change the weather's readings.
    /// The history's revision whose weather readings ``weather`` holds every one of, or `nil` when
    /// that isn't known: a read hasn't answered, failed, or the fill stored readings since.
    let revision: Int?
    /// The weather readings of this appearance.
    private let live: [PressureReading]
    // Kept apart so the history's answer replaces them rather than adding to them: what it answers
    // holds them, or no longer does (a history started over).
    /// The weather readings an earlier screen kept, shown until the history answers.
    private let carried: [PressureReading]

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
            live: [first],
            carried: [],
            history: .unread(attemptsLeft: 2),
            revision: nil
        )
    }

    /// The weather readings a read of the history at `revision` returned when the barometer gave no
    /// reading, its newest the newest reading; `nil` when there are none.
    init?(read: [PressureReading], revision: Int) {
        let weather = read.filter { $0.source == .weather }
        guard let latest = weather.max(by: { $0.timestamp < $1.timestamp }) else { return nil }
        self.init(newest: latest, barometer: nil, live: weather, carried: [], history: .read, revision: revision)
    }

    /// The first readings the weather fill stored while the screen showed, before the barometer's
    /// first reading and the history; `nil` when there are none.
    init?(stored: [PressureReading]) {
        guard let latest = stored.max(by: { $0.timestamp < $1.timestamp }) else { return nil }
        self.init(newest: latest, barometer: nil, live: stored, carried: [], history: .unread(attemptsLeft: 2), revision: nil)
    }

    private init(
        newest: PressureReading,
        barometer: PressureReading?,
        live: some Sequence<PressureReading>,
        carried: some Sequence<PressureReading>,
        history: HistoryRead,
        revision: Int?
    ) {
        let start = newest.timestamp.addingTimeInterval(-Self.span)
        self.newest = newest
        self.barometer = barometer
        self.live = live.filter { $0.source == .weather && $0.timestamp >= start }
        self.carried = carried.filter { $0.source == .weather && $0.timestamp >= start }
        self.history = history
        self.revision = revision
    }

    // The history's revision tells whether anything but this screen changed it since: a fill while
    // the screen was away, a sync, a history started over. Only then is it read again, and until it
    // answers the screen draws what it kept, so the line it showed never goes and comes back.
    /// These readings as a screen made again starts from them, with the history now at `revision`:
    /// as they are when they hold every weather reading of it, else carried until it is read again.
    func resumed(atRevision revision: Int) -> RecentReadings {
        if history == .read, self.revision == revision { return self }
        return RecentReadings(
            newest: newest,
            barometer: barometer,
            live: [],
            carried: weather,
            history: .unread(attemptsLeft: 2),
            revision: nil
        )
    }

    // Readings older than the span can't be within half an hour of a day before the newest weather
    // reading, now or after any later reading, so dropping them changes no trend; it keeps the work
    // per reading from growing while the screen stays open.
    /// These readings with `reading` as the newest, less those taken further before it than the span.
    func adding(_ reading: PressureReading) -> RecentReadings {
        RecentReadings(
            newest: reading,
            barometer: reading.source == .barometer ? reading : barometer,
            live: live + [reading],
            carried: carried,
            history: history,
            revision: revision
        )
    }

    // The fill stores whole hours, up to the current one, so its readings are usually older than
    // the barometer's newest; the newest stays the later of the two. Its write is one the screen
    // can't tell from another's, so the revision is no longer known.
    /// These readings with the weather readings the fill stored, the newest of them the newest
    /// reading when it is later than ``newest``.
    func adding(stored: [PressureReading]) -> RecentReadings {
        RecentReadings(newest: later(than: stored), barometer: barometer, live: live + stored, carried: carried, history: history, revision: nil)
    }

    // The revision is read before the read starts, so a write that lands while it runs leaves an
    // older revision than the store's, and the next screen reads again.
    /// These readings with a read of the history started at `revision`, which spends one attempt.
    func readingHistory(at revision: Int) -> RecentReadings {
        guard case .unread(let attemptsLeft) = history else { return self }
        return RecentReadings(
            newest: newest,
            barometer: barometer,
            live: live,
            carried: carried,
            history: .reading(attemptsLeft: attemptsLeft - 1),
            revision: revision
        )
    }

    // A screen made again reads up to now, so its answer may hold a weather reading later than the
    // newest it kept.
    /// These readings with what a read of the history returned: its readings from the span, in place
    /// of those an earlier screen kept, its newest the newest reading when later than ``newest``; or,
    /// when `earlier` is `nil` because the read failed, none, with the history left unread.
    func merging(_ earlier: [PressureReading]?) -> RecentReadings {
        guard case .reading(let attemptsLeft) = history else { return self }
        guard let earlier else {
            return RecentReadings(
                newest: newest,
                barometer: barometer,
                live: live,
                carried: carried,
                history: .unread(attemptsLeft: attemptsLeft),
                revision: nil
            )
        }
        // A reading the screen saved before the read began comes back in it too; PressureTendency
        // counts readings taken at the same moment as one.
        let weather = earlier.filter { $0.source == .weather }
        return RecentReadings(
            newest: later(than: weather),
            barometer: barometer,
            live: live + weather,
            carried: [],
            history: .read,
            revision: revision
        )
    }

    // Exactly one step, from the revision these readings hold, is the screen's own write and nothing
    // else's; any other count means another write landed too, so the revision is no longer known.
    /// These readings once the screen kept a barometer reading in the history, which went from
    /// `change.before` to `change.after` around the write.
    func recording(_ change: RevisionChange) -> RecentReadings {
        let known = revision == change.before && (change.after == change.before || change.after == change.before + 1)
        return RecentReadings(
            newest: newest,
            barometer: barometer,
            live: live,
            carried: carried,
            history: history,
            revision: known ? change.after : nil
        )
    }

    /// The later of ``newest`` and the newest of `readings`.
    private func later(than readings: [PressureReading]) -> PressureReading {
        guard let latest = readings.max(by: { $0.timestamp < $1.timestamp }), latest.timestamp > newest.timestamp else { return newest }
        return latest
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
    /// The history's revision just before and just after one of the screen's writes.
    struct RevisionChange: Equatable, Sendable {
        /// The revision read before the write.
        let before: Int
        /// The revision read after it ended.
        let after: Int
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
