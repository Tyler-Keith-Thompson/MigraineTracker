import Afluent
import BarometerService
import HistoryBackfill
import Foundation
import LocationService
import MigraineLog
import os
import PressureHistory
import PressureTrend

/// The barometer's readings and the weather source's as the home screen shows them: the newest of
/// each with the trend at the newest's time, the first barometer reading of each minute kept in the
/// pressure history, with roughly where it was taken, as it arrives. The weather source's go on showing after the
/// barometer's end.
struct LiveReadings {
    private static let logger = Logger(subsystem: "HomeFeature", category: "LiveReadings")
    /// The barometer's readings.
    let readings: PressureReadings
    /// The history the trend is read from and each reading is kept in.
    let historyStore: PressureHistoryStore
    /// Where each reading was taken, when the person has let the app know.
    let locationService: LocationService
    /// The weather readings the weather fill stores while the screen shows.
    let storedReadings: StoredWeatherReadings
    // The migraine log's clock, the one wall clock the screen has: asked only when the barometer
    // ends before its first reading, which leaves no reading to time the history's read by.
    /// The time the history is read up to when the barometer gives no reading.
    let clock: WallClock

    /// What the screen is told: the pressure to show with the trend at the newest reading's time and
    /// the weather readings of the span before it, or the error the barometer's readings ended with
    /// when there is no weather reading to show.
    enum Update: Equatable {
        case reading(ShownPressure, PressureTendency, weather: [PressureReading])
        case ended(BarometerError)
    }

    /// What reaches the loop in ``run(from:isolation:show:keep:sealedUnderMissingKey:)``: a barometer
    /// reading, weather readings the fill stored, what a read of the history started at a revision
    /// returned (`nil` when it failed), how the revision moved around one of the screen's writes, that
    /// a read failed because the history is sealed under a key this device doesn't hold, or the error
    /// the barometer's readings ended with.
    private enum Event: Sendable {
        case reading(PressureReading)
        case stored([PressureReading])
        case history([PressureReading]?, revision: Int)
        case recorded(RecentReadings.RevisionChange)
        case sealedUnderMissingKey
        case ended(BarometerError)
    }

    // Each save, with the location it waits for, runs as a child of a discarding task group rather
    // than inline, so a slow lookup or store never holds the next reading back from the screen, and
    // rather than as a Task of its own, so cancelling the run cancels the saves still running along
    // with the readings.
    //
    // The history is read in a child of the same group, so the first reading shows at once, with
    // the trend unknown, while the store decrypts a day of readings. The readings and what the read
    // returns come to the loop as events through one stream, and RecentReadings folds them in the
    // order they come; a read that fails or is cancelled leaves the readings going. It is read at
    // the first reading, for the span before it (and once more at the next reading when that read
    // fails; see RecentReadings), and the readings after it are added in memory rather than read
    // back from the store each time. Read at the first reading rather than when the run starts, so
    // the trend is worked out at the time of the newest reading without asking a clock.
    //
    // The weather fill's readings come as events too, from a subscription made before the history is
    // read, so a fill that lands while the read runs reaches the screen one way or both. The
    // subscription is read in a task of its own rather than a child of the group: the group waits
    // for its children once the run is cancelled, and the subscription never ends by itself.
    //
    // When the barometer's readings end, the weather's go on: the device may have no barometer, or
    // the person may have turned motion access off, and the weather's sea-level pressure is the
    // screen's main figure. Ending before the first reading, they leave the history unread, so it
    // is read then for the span before now, and the error shows only when it holds no weather
    // reading.
    //
    // A screen made again starts from the readings the last one kept (`kept`), resumed at the
    // history's revision now: whole, and with no read, when nothing but that screen wrote to it
    // since; otherwise carried until a read answers. Each change to them is handed to `keep`.
    //
    // The group's body names `isolation`, so the loop, and with it `show` and
    // `sealedUnderMissingKey`, runs on the caller's actor: a closure is isolated to an isolated
    // parameter only when it captures it (SE-0420), and one that doesn't is nonisolated and runs on
    // the global executor. There, the home screen's models changed off the main actor, and SwiftUI,
    // reading one on the main thread at that moment, now and then missed the change for good.
    /// Reads the readings until the task is cancelled, calling `show` with each, and again when the
    /// history's answer changes the trend; the weather's go on after the barometer's end.
    ///
    /// - Parameters:
    ///   - kept: The readings an earlier screen kept, or `nil` for none.
    ///   - isolation: The actor `show`, `keep` and `sealedUnderMissingKey` are called on.
    ///   - show: Called with each update, in order.
    ///   - keep: Called with the readings each time they change, for a screen made again to start from.
    ///   - sealedUnderMissingKey: Called each time a read of the history fails because it holds
    ///     records sealed under a key this device doesn't hold.
    func run(
        from kept: RecentReadings?,
        isolation: isolated (any Actor)? = #isolation,
        show: (Update) -> Void,
        keep: (RecentReadings) -> Void,
        sealedUnderMissingKey: () -> Void
    ) async {
        let readings = readings
        let (events, continuation) = AsyncStream.makeStream(of: Event.self)
        let subscription = storedReadings.subscription()
        let stored = Task {
            while let readings = try? await subscription.next() {
                continuation.yield(.stored(readings))
            }
        }
        defer { stored.cancel() }
        await withDiscardingTaskGroup { group in
            isolation?.assertIsolated()
            group.addTask {
                do throws(BarometerError) {
                    for try await reading in readings {
                        continuation.yield(.reading(reading))
                    }
                } catch {
                    continuation.yield(.ended(error))
                }
            }
            // Read only when there is something kept to resume, so a first screen asks the history
            // nothing before its first reading.
            var recent = kept.map { $0.resumed(atRevision: historyStore.revision) }
            var barometerEnded: BarometerError?
            // Every reading shows and counts toward the trend; only the first of each minute is
            // kept in the history (charter D10).
            var recorder = OncePerMinute()
            for await event in events {
                switch event {
                case .reading(let reading):
                    let current = readHistoryIfNeeded(recent?.adding(reading) ?? RecentReadings(reading), in: &group, to: continuation)
                    recent = current
                    show(Self.update(current, barometerEnded: barometerEnded))
                    record(reading, admittedBy: &recorder, in: &group, to: continuation)
                case .stored(let readings):
                    storing(readings, in: &recent, barometerEnded: barometerEnded, group: &group, to: continuation).map(show)
                case .history(let earlier, let revision):
                    Self.answer(earlier, at: revision, to: &recent, barometerEnded: barometerEnded).map(show)
                case .recorded(let change):
                    recent = recent?.recording(change)
                case .sealedUnderMissingKey:
                    sealedUnderMissingKey()
                case .ended(let error):
                    barometerEnded = error
                    ending(&recent, with: error, in: &group, to: continuation).map(show)
                }
                recent.map(keep)
            }
        }
    }

    /// What the screen is told once the fill stored `readings`, `recent` updated with them and a
    /// read of the history started in `group` when they need one, its answer sent to
    /// `continuation`; `nil` when there are none to show.
    private func storing(
        _ readings: [PressureReading],
        in recent: inout RecentReadings?,
        barometerEnded: BarometerError?,
        group: inout DiscardingTaskGroup,
        to continuation: AsyncStream<Event>.Continuation
    ) -> Update? {
        guard let added = recent?.adding(stored: readings) ?? RecentReadings(stored: readings) else { return nil }
        let current = readHistoryIfNeeded(added, in: &group, to: continuation)
        recent = current
        return Self.update(current, barometerEnded: barometerEnded)
    }

    // Readings a screen made again resumed may still need the history, which no barometer reading
    // will now ask for; it is read then for the span before now, as with none.
    /// What the screen is told of `recent` when the barometer's readings end with `error`, a read of
    /// the history before now started in `group` when it needs one, its answer sent to
    /// `continuation`; `nil` when it has no reading yet, and the read is started all the same.
    private func ending(
        _ recent: inout RecentReadings?,
        with error: BarometerError,
        in group: inout DiscardingTaskGroup,
        to continuation: AsyncStream<Event>.Continuation
    ) -> Update? {
        guard let current = recent else {
            readHistory(before: clock.now, in: &group, to: continuation)
            return nil
        }
        guard current.needsHistory else { return Self.update(current, barometerEnded: error) }
        let reading = current.readingHistory(at: readHistory(before: clock.now, in: &group, to: continuation))
        recent = reading
        return Self.update(reading, barometerEnded: error)
    }

    /// What the screen is told when a read of the history answers `earlier`, `recent` updated with
    /// it; `nil` when the answer changes nothing the screen shows.
    private static func answer(
        _ earlier: [PressureReading]?,
        at revision: Int,
        to recent: inout RecentReadings?,
        barometerEnded: BarometerError?
    ) -> Update? {
        if let current = recent?.merging(earlier) {
            recent = current
            return update(current, barometerEnded: barometerEnded)
        }
        // Otherwise the read started when the barometer ended before its first reading.
        guard let barometerEnded else { return nil }
        recent = earlier.flatMap { RecentReadings(read: $0, revision: revision) }
        return recent.map { update($0, barometerEnded: barometerEnded) } ?? .ended(barometerEnded)
    }

    /// What the screen is told of `recent`, once the barometer's readings have ended with
    /// `barometerEnded` when they have.
    private static func update(_ recent: RecentReadings, barometerEnded: BarometerError?) -> Update {
        guard let barometerEnded else { return .reading(recent.shown, recent.tendency, weather: recent.weather) }
        guard let shown = recent.shown.barometerEnded(barometerEnded) else { return .ended(barometerEnded) }
        return .reading(shown, recent.tendency, weather: recent.weather)
    }

    /// Keeps `reading` in the history, with its location, in a task of `group`'s, when `recorder`
    /// admits it, sending how the history's revision moved around the write to `continuation`.
    private func record(
        _ reading: PressureReading,
        admittedBy recorder: inout OncePerMinute,
        in group: inout DiscardingTaskGroup,
        to continuation: AsyncStream<Event>.Continuation
    ) {
        guard recorder.admit(reading.timestamp) else { return }
        let historyStore = historyStore
        let locationService = locationService
        group.addTask {
            let change = await Self.save(reading, locatedBy: locationService, to: historyStore)
            continuation.yield(.recorded(change))
        }
    }

    /// `recent`, with a read of the history for the span before its newest reading started in
    /// `group` when it needs one, its answer sent to `continuation`.
    private func readHistoryIfNeeded(
        _ recent: RecentReadings,
        in group: inout DiscardingTaskGroup,
        to continuation: AsyncStream<Event>.Continuation
    ) -> RecentReadings {
        guard recent.needsHistory else { return recent }
        return recent.readingHistory(at: readHistory(before: recent.newest.timestamp, in: &group, to: continuation))
    }

    /// Starts a read of the history for the span before `time` in `group`, its answer sent to
    /// `continuation`, and returns the history's revision read just before it.
    @discardableResult
    private func readHistory(
        before time: Date,
        in group: inout DiscardingTaskGroup,
        to continuation: AsyncStream<Event>.Continuation
    ) -> Int {
        let revision = historyStore.revision
        let read = historyStore.readings(in: RecentReadings.historySpan(before: time))
        group.addTask {
            let answer = await RecentReadings.history(from: read)
            continuation.yield(.history(answer.readings, revision: revision))
            if answer == .sealedUnderMissingKey {
                continuation.yield(.sealedUnderMissingKey)
            }
        }
        return revision
    }

    // A failed or cancelled save is logged and the screen goes on showing the reading: the person
    // can do nothing about it. That minute is lost, since OncePerMinute has already let its first
    // reading through and holds back the rest of the minute; the next minute's first reading is
    // saved as usual. Losing a minute now and then is accepted under charter D10, which keeps at
    // most one reading a minute, not one every minute. A reading with no location (the person said
    // no, or the device couldn't tell) is still kept, just without the place.
    // The revision is read right around the write, after the location's wait, so another write is
    // less likely to land between the two reads and leave the revision unknown.
    /// Keeps `reading` in the history, located where `locationService` says, and returns how the
    /// history's revision moved around the write.
    private static func save(
        _ reading: PressureReading,
        locatedBy locationService: LocationService,
        to historyStore: PressureHistoryStore
    ) async -> RecentReadings.RevisionChange {
        let location = try? await locationService.currentLocation().execute()
        let located = reading.located(at: location.map(BarometerService::Coordinate.init))
        let before = historyStore.revision
        do {
            try await historyStore.append([located]).execute()
        } catch is CancellationError {
            logger.debug("Saving a reading was cancelled")
        } catch let error as PressureHistoryError {
            // Payload-free, so it names the failure and carries nothing the person recorded.
            logger.error("Saving a reading failed: \(String(describing: error), privacy: .public)")
        } catch {
            // The store throws nothing else, but an error of unknown shape could carry a value.
            logger.error("Saving a reading failed: \(String(describing: error), privacy: .private)")
        }
        return RecentReadings.RevisionChange(before: before, after: historyStore.revision)
    }
}
