import Afluent
import Foundation
import LocalNotificationsModule
import MigraineLog
import MigrainePrediction
import os
import PressureHistory

// What follows an assessment, apart from the assessment itself so each file keeps to one job: the
// notifications a risk can send, keeping the models fitted for it, and logging a failed read.
extension _MigraineRiskService {
    func notificationPermission() -> any AsynchronousUnitOfWork<NotificationPermission> {
        notifications.permission()
    }

    func requestNotificationPermission() -> any AsynchronousUnitOfWork<NotificationPermission> {
        notifications.requestPermission()
    }

    func dayAheadPrecision() -> any AsynchronousUnitOfWork<[PainKind.Category: DayAheadPrecision]> {
        let service = self
        return DeferredTask { try await service.serially { await service.precisionNow() }.get() }
    }

    // Failing closed: a record that couldn't be read may say an alert went out within the day. While
    // any kind's is unknown, no model is kept, which would replace it with one that doesn't, so no
    // kind is notified either: a notification of a kind whose record is known would be remembered
    // only in memory, and sent again after a relaunch the same day.
    /// The alert record of each of `kinds`, the one the service remembers first, as it is the newest
    /// whether or not the store kept it; or `nil` when any kind's is unknown.
    func alertRecords(
        of kinds: some Sequence<PainKind.Category>,
        in read: StoredModelsRead
    ) -> [PainKind.Category: HighRiskAlert]? {
        var records: [PainKind.Category: HighRiskAlert] = [:]
        for kind in kinds {
            guard let record = lastAlerts[kind] ?? read.alertRecord(of: kind) else { return nil }
            records[kind] = record
        }
        return records
    }

    // While the person doesn't want it, the record says no match, whatever the weather: so turning
    // it on while a match shows tells them of it at the next risk, and a record kept while it was off
    // holds nothing of matches they never asked about. Rejected: leaving the record as it was while
    // off, which kept a match recorded before it was turned off, so turning it off and on again while
    // the same match showed told nothing.
    // In the quiet hours the record is left as it was, so a match still showing once they end is
    // told of then rather than counted as told.
    /// `alert` after the weather's `match` with the episodes of `kind` at `now`, the person told when
    /// it turned to a match, they want to be and allow it, and none went out in the day before; while
    /// they don't want to be, `alert` recording no match and nothing sent; in the quiet hours, `alert`
    /// as it is.
    func recordingMatch(_ match: MigraineMatch, of kind: PainKind.Category, at now: Date, in alert: HighRiskAlert) async -> HighRiskAlert {
        guard matchNotification.isOn else { return alert.recordingMatch(false, at: now, sent: false) }
        guard !isQuiet(at: now) else { return alert }
        let matched = !match.matches.isEmpty
        guard alert.isMatchDue(matched, at: now) else { return alert.recordingMatch(matched, at: now, sent: false) }
        let sent = await post(.forecastMatch(of: kind))
        return alert.recordingMatch(matched, at: now, sent: sent)
    }

    /// Shows `notification` when the person allows notifications, and says whether it went out.
    func post(_ notification: LocalNotification) async -> Bool {
        do {
            guard try await notifications.permission().execute() == .allowed else { return false }
            try await notifications.post(notification).execute()
            return true
        } catch {
            Self.logger.error("Posting a notification failed: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    /// Keeps `models` unless they are `stored`, the ones kept already, and says whether they are
    /// kept; a failure is logged, and the models are fitted again next time.
    func keep(_ models: [PainKind.Category: StoredMigraineModel], over stored: [PainKind.Category: StoredMigraineModel]) async -> Bool {
        guard models != stored else { return true }
        do {
            try await modelStore.keep(models).execute()
            return true
        } catch {
            Self.logger.error("Keeping the models failed: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    /// Logs why reading the history for a risk failed.
    static func log(_ error: any Error) {
        switch error {
        case is CancellationError:
            logger.debug("Working out the risk was cancelled")
        case let error as PressureHistoryError:
            // Payload-free, so it names the failure and carries no reading.
            logger.error("Reading the history for the risk failed: \(String(describing: error), privacy: .public)")
        default:
            // Nothing else is thrown, but an error of unknown shape could carry a value.
            logger.error("Working out the risk failed: \(String(describing: error), privacy: .private)")
        }
    }
}
