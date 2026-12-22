import Afluent
import CalendarService
import Foundation
import HealthService
import Hunches
import MigraineLog
import MigrainePrediction

// Apart from the service's main file, to keep it under the length limit: the reads that decide
// whether the risks are worked out again, and the model they are worked out from.
extension _MigraineRiskService {
    /// The timing of each stage of a risk, in the device's log.
    var timing: StageTiming {
        StageTiming(subsystem: "MigraineRiskService", category: "MigraineRiskService", clock: waitClock)
    }

    /// What the risks at `now` are worked out from, as far as it can be told without reading it.
    func inputs(at now: Date) async -> RiskInputs {
        RiskInputs(
            logRevision: migraineLog.revision,
            historyRevision: history.revision,
            hour: Self.wholeHour(before: now),
            calendar: calendar,
            calendarAccess: calendarService.access,
            healthAccess: try? await healthService.featureAccess().execute(),
            medicationAccess: try? await healthService.medicationAccess().execute(),
            tellsOfMatches: matchNotification.isOn,
            hunchRevision: hunchNotification.isOn ? hunchStore.revision : nil
        )
    }

    /// What the store holds: the models kept, or that they can't be read, now or ever.
    func storedModels() async -> StoredModelsRead {
        do {
            return .read(try await modelStore.models().execute())
        } catch let error as MigraineModelStoreError where error.losesTheModel {
            Self.logger.notice("The stored models can never be opened, so they are fitted again: \(String(describing: error), privacy: .public)")
            return .lost
        } catch {
            Self.logger.notice("Reading the stored models failed for now, so they are fitted again: \(String(describing: error), privacy: .public)")
            return .unreadable
        }
    }

    /// `stored` when it holds a predictor fitted to the hours and the entries in `log` of the time
    /// `reads` are for, and the model fitted to them and the hours since the log's start otherwise,
    /// with `alert` as its alert record (`stored` kept without Health).
    func currentModel(
        stored: StoredMigraineModel?,
        alert: HighRiskAlert,
        log: KindLog,
        reads: inout HistoryReads
    ) async throws -> CurrentModel {
        let hours = Self.trainingHours(at: reads.now)
        let trainedThrough = hours.upperBound
        if let stored, let predictor = stored.predictor, stored.trainedThrough == trainedThrough, stored.migrainesLogged == log.entries.count,
           !predictor.asksForMigraines(alreadyLogged: log.entries.count) {
            return CurrentModel(predictor: predictor, stored: stored)
        }
        let predictor: MigrainePredictor
        if log.entries.count < MigrainePredictor.migrainesNeeded {
            // Nothing to read: with too few entries the predictor fits nothing.
            predictor = MigrainePredictor(examples: [], migrainesLogged: log.entries.count, loggingStart: log.loggingStart)
        } else {
            let trainingSet = try await reads.trainingSet(hours: hours, migraineStarts: log.entries.map(\.start))
            predictor = MigrainePredictor(examples: trainingSet.examples, migrainesLogged: log.entries.count, loggingStart: log.loggingStart)
            // Health that couldn't be read is left out of this risk alone: the one kept stays to be fitted again.
            guard !reads.fittedWithoutHealth else {
                return CurrentModel(predictor: predictor, stored: stored?.with(alert)
                    ?? StoredMigraineModel(predictor: nil, trainedThrough: .distantPast, migrainesLogged: log.entries.count, alert: alert))
            }
        }
        return CurrentModel(
            predictor: predictor,
            stored: StoredMigraineModel(predictor: predictor, trainedThrough: trainedThrough, migrainesLogged: log.entries.count, alert: alert)
        )
    }
}
