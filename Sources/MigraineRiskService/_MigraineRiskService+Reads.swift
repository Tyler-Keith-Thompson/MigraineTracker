import Afluent
import CalendarService
import Foundation
import HealthService
import Hunches
import MigraineLog
import MigrainePrediction
import Telemetry

// Apart from the service's main file, to keep it under the length limit: the reads that decide
// whether the risks are worked out again, and the model they are worked out from.
extension _MigraineRiskService {
    /// The timing of each stage of a risk: a signpost, a span and a duration, and a line in the
    /// device's log.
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
            dataUse: dataUseSwitches.now,
            tellsOfMatches: matchNotification.isOn,
            hunchRevision: hunchNotification.isOn ? hunchStore.revision : nil,
            movementRevision: movementStore.revision,
            isQuiet: isQuiet(at: now)
        )
    }

    /// The reads of one risk at `now`, under the switches as they stand as it begins.
    func historyReads(at now: Date) -> HistoryReads {
        HistoryReads(
            history: history,
            calendarService: calendarService,
            healthService: healthService,
            movementStore: movementStore,
            negativeAnswers: NegativeAnswersRead(from: modelStore),
            locationService: locationService,
            forecastService: forecastService,
            clock: waitClock,
            now: now,
            calendar: calendar,
            timing: timing,
            lastHealthReadGaps: lastHealthReadGaps,
            dataUse: dataUseSwitches.now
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

    // A model fitted under other switches is fitted again, as the person expects a switch turned off
    // to stop their data counting at once, and one turned back on to count again, though the stores
    // and the hour are as they were. The calendar and Health services read the switches as each read
    // runs, so a switch flipped since the pass began makes the next risk's inputs differ, and that
    // risk is worked out again.
    /// `stored` when it holds a predictor fitted to the hours and the entries in `log` of the time
    /// `reads` are for, under the switches `reads` began with, and the model fitted to them and the hours
    /// since the log's start otherwise, with `alert` as its alert record (`stored` kept without
    /// Health, movement or the No answers).
    func currentModel(
        stored: StoredMigraineModel?,
        alert: HighRiskAlert,
        log: KindLog,
        reads: inout HistoryReads
    ) async throws -> CurrentModel {
        // One value a pass, as its reads are shared by every kind: a switch flipped while a kind
        // reads stamps no model with a value other than the one its data was read under.
        let dataUse = reads.dataUse
        let hours = Self.trainingHours(at: reads.now)
        let trainedThrough = hours.upperBound
        if let stored, let predictor = stored.predictor, stored.trainedThrough == trainedThrough, stored.migrainesLogged == log.entries.count,
           stored.dataUse == dataUse, !predictor.asksForMigraines(alreadyLogged: log.entries.count) {
            return CurrentModel(predictor: predictor, stored: stored)
        }
        let predictor: MigrainePredictor
        if log.entries.count < MigrainePredictor.migrainesNeeded {
            // Nothing to read: with too few entries the predictor fits nothing.
            predictor = MigrainePredictor(examples: [], migrainesLogged: log.entries.count, loggingStart: log.loggingStart)
        } else {
            let answers = try await reads.negativeAnswers.hours()
            let trainingSet = try await reads.trainingSet(hours: hours, log: log.painLog(negativeAnswers: answers))
            let fitting = timing.begin("Fitting the model")
            predictor = MigrainePredictor(examples: trainingSet.examples, migrainesLogged: log.entries.count, loggingStart: log.loggingStart)
            timing.end(fitting)
            // Health, movement or answers that couldn't be read are left out of this risk alone: the one kept stays to be fitted again.
            // A switch flipped during the pass leaves the data read under either value, so the model
            // isn't kept; the next pass's inputs differ and fit it again.
            guard !reads.fittedWithoutHealth, !reads.fittedWithoutMovement, !reads.negativeAnswers.wereLeftOut,
                  dataUseSwitches.now == dataUse else {
                return CurrentModel(predictor: predictor, stored: stored?.with(alert)
                    ?? StoredMigraineModel(predictor: nil, trainedThrough: .distantPast, migrainesLogged: log.entries.count, alert: alert))
            }
        }
        return CurrentModel(
            predictor: predictor,
            stored: StoredMigraineModel(
                predictor: predictor, trainedThrough: trainedThrough, migrainesLogged: log.entries.count, alert: alert, dataUse: dataUse
            )
        )
    }
}
