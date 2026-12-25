import Foundation
import Hunches
import InsightsModule
import LocalNotificationsModule
import PressureUnits

// Apart from the service's main file, to keep it under the length limit: telling the person when
// one of their hunches holds.
// The check Insights makes, over the day up to now and the forecast after it and no episode, which
// costs a few dozen hours: only when it last held and when it holds next are read. The three hours up
// to now, as the risk reads now: a fill or two may be missed. Twelve hours ahead: enough to plan a
// day by, and near enough that the forecast is still close to what comes.
// Rejected: a notification for every hour it holds (a hunch on a low pressure holds for days), and
// counting a forecast hour only once the history reaches it (the person would be told too late to
// plan by it).
extension _MigraineRiskService {
    /// How far before now an hour a hunch held at counts as now: the risk's freshness, 3 hours.
    static let hunchHeldSince: TimeInterval = freshness
    /// How far ahead of now an hour of the forecast a hunch holds at is told of: 12 hours.
    static let hunchLookAhead: TimeInterval = 12 * 60 * 60
    /// The least time between two notifications of one hunch: a day.
    static let hunchAlertInterval: TimeInterval = 24 * 60 * 60

    /// Tells the person of each hunch that holds now or within ``hunchLookAhead`` of `now`, once in
    /// ``hunchAlertInterval`` at most for each with the same conditions (a hunch whose conditions
    /// changed may be told of again at once), while they asked to be told and allow it; and whether
    /// everything was read, so the risk need not be worked out again for it.
    ///
    /// Nothing goes out while the hunches, the hours they are read over, or the record of the last
    /// notifications can't be read, nor in the person's quiet hours, which the risk's inputs tell
    /// apart so the next risk after them tells of what holds then.
    func notifyOfHunches(at now: Date, reads: inout HistoryReads) async -> Bool {
        guard hunchNotification.isOn, !isQuiet(at: now) else { return true }
        let hunches: [Hunch]
        do {
            hunches = try await hunchStore.hunches().execute()
        } catch {
            // A HunchStoreError, payload-free, or a cancellation.
            Self.logger.notice("Reading the hunches failed, so none is told of: \(String(describing: error), privacy: .public)")
            return false
        }
        guard !hunches.isEmpty else { return true }
        guard let record = await hunchAlertRecord() else {
            Self.logger.notice("The hunches' alert record couldn't be read, so none is told of")
            return false
        }
        let hours: HunchHours
        do {
            hours = try await reads.hunchHoursAhead()
        } catch {
            Self.log(error)
            return false
        }
        // By each hunch's alert identifier, so a hunch whose conditions changed is told of again.
        var updated = record.filter { id, _ in hunches.contains { $0.alertIdentifier == id } }
        for hunch in hunches {
            guard updated[hunch.alertIdentifier].map({ now.timeIntervalSince($0) >= Self.hunchAlertInterval }) ?? true,
                  let holdsNow = holding(hunch, over: hours, at: now) else { continue }
            if await post(hunchNotification(hunch, now: holdsNow)) {
                updated[hunch.alertIdentifier] = now
            }
        }
        if updated != record {
            lastHunchAlerts.records = updated
            do {
                try await modelStore.keepHunchAlerts(updated).execute()
            } catch {
                Self.logger.error("Keeping the hunches' alert record failed: \(String(describing: error), privacy: .public)")
            }
        }
        return hours.forecastRead
    }

    /// Whether `hunch` holds over `hours` at `now`: `true` at an hour of the ``hunchHeldSince`` up to
    /// it, `false` only at an hour of the forecast within ``hunchLookAhead`` after it, `nil` at
    /// neither.
    private func holding(_ hunch: Hunch, over hours: HunchHours, at now: Date) -> Bool? {
        // Only a cancellation is thrown, which the queue's job never sees.
        guard let check = try? HunchCheck(
            hunch: hunch,
            examples: hours.examples,
            forecastHours: hours.forecastHours,
            entries: [],
            calendar: calendar,
            now: now
        ) else { return nil }
        if let held = check.lastHeld, held >= now.addingTimeInterval(-Self.hunchHeldSince) {
            return true
        }
        if let next = check.nextHolds, next <= now.addingTimeInterval(Self.hunchLookAhead) {
            return false
        }
        return nil
    }

    /// The notification that `hunch` holds, now or ahead, in the person's units.
    private func hunchNotification(_ hunch: Hunch, now: Bool) -> LocalNotification {
        .hunchHolds(
            hunch,
            now: now,
            pressureUnit: pressureUnitPreference.unit,
            temperatureUnit: temperatureUnitPreference.unit,
            locale: calendar.locale ?? .autoupdatingCurrent
        )
    }

    /// When a notification of each hunch last went out, as the service remembers it or the store
    /// keeps it; none when the store's can never be opened, or `nil` when it can't be read for now.
    private func hunchAlertRecord() async -> [UUID: Date]? {
        if let remembered = lastHunchAlerts.records {
            return remembered
        }
        do {
            let kept = try await modelStore.hunchAlerts().execute()
            lastHunchAlerts.records = kept
            return kept
        } catch let error as MigraineModelStoreError where error.losesTheModel {
            return [:]
        } catch {
            return nil
        }
    }
}
