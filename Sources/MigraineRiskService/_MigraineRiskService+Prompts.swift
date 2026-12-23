import Foundation
import MigraineLog
import RiskQuestionModule
import MigrainePrediction

// Apart from the service's main file, to keep it under the length limit: what a kind's high risk
// does. Being told a migraine is on its way can bring one on (MT-99), so by default the person is
// only asked whether it is here; a kind warns ahead once its day-ahead predictions, scored silently,
// are right 9 times in 10 (DayAheadPrecision), and only while the forecast they rest on was read.
// Inside the quiet hours nothing goes out: the highest risk there is kept, and asked about once they
// end ("Did you have a migraine around 2 AM?"), never as a warning, as it asks about what happened.
// Rejected: a notification scheduled for the end of the quiet hours (whether an entry came overnight
// is known only then), and warning from a risk worked out without the forecast (the owner: not from
// unreliable weather reports).
extension _MigraineRiskService {
    /// `alert` after the risk of `kind` worked out at the time of `reads`: a day-ahead prediction
    /// recorded when the risk is high, the forecast was read and no entry of the kind started in the
    /// day before; the night's peak asked about once the quiet hours have ended; inside them the peak
    /// kept and nothing sent; outside them, when a question is due, the person asked, or warned once
    /// the kind has earned it.
    ///
    /// - Parameters:
    ///   - alert: The kind's record before this risk.
    ///   - risk: The risk worked out.
    ///   - kind: The kind of pain.
    ///   - log: The kind's entries.
    ///   - reads: The reads the risk was worked out from: its time, and whether they held the
    ///     forecast's hours ahead.
    func prompting(_ alert: HighRiskAlert, of risk: MigraineRisk, kind: PainKind.Category, log: KindLog, reads: HistoryReads) async -> HighRiskAlert {
        let now = reads.now
        let forecastRead = reads.predictsAhead
        let quietHours = quietHoursPreference.quietHours
        let isQuiet = quietHours.contains(now, in: calendar)
        let lastEntryStart = log.entries.map(\.start).filter { $0 <= now }.max()
        var alert = risk.level == .high && forecastRead
            ? alert.recordingPrediction(at: Self.wholeHour(before: now), madeAt: now, lastEntryStart: lastEntryStart)
            : alert
        if alert.quietPeak != nil, !isQuiet {
            let hour = alert.morningQuestion(at: now, lastEntryStart: lastEntryStart, quietHours: quietHours, calendar: calendar)
            var sent = false
            if let hour {
                sent = await ask(RiskQuestion(kind: kind, moment: .overnight(hour: hour)))
            }
            alert = alert.recordingMorningQuestion(at: now, sent: sent)
        }
        if isQuiet {
            if risk.level == .high, risk.certainty >= HighRiskAlert.minimumCertainty,
               let quietSince = quietHours.start(ofWindowContaining: now, in: calendar) {
                let peak = QuietPeak(workedOutAt: now, probability: risk.probability, quietSince: quietSince, calendar: calendar)
                alert = alert.recordingQuietPeak(peak)
            }
            return alert.recording(risk.level, at: now, sent: false)
        }
        guard alert.isDue(for: risk.level, certainty: risk.certainty, at: now, lastEntryStart: lastEntryStart) else {
            return alert.recording(risk.level, at: now, sent: false)
        }
        let precision = DayAheadPrecision(scores: alert.predictions.scored(against: log.entries.map(\.start), at: now), calendar: calendar)
        let warns = precision.stage == .warning && forecastRead
        let sent = warns ? await post(.riskWarning(of: kind)) : await ask(RiskQuestion(kind: kind, moment: .now(askedAt: now)))
        return alert.recording(risk.level, at: now, sent: sent)
    }

    /// Asks `question` when the person allows notifications, and says whether it went out.
    func ask(_ question: RiskQuestion) async -> Bool {
        do {
            return await post(try .riskQuestion(question, calendar: calendar))
        } catch {
            // Only an EncodingError, which a question never causes.
            Self.logger.error("A question couldn't be written: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    /// Whether the person's quiet hours hold `now`.
    func isQuiet(at now: Date) -> Bool {
        quietHoursPreference.quietHours.contains(now, in: calendar)
    }
}

extension _MigraineRiskService {
    // The record the service remembers first, as the risk does, then the one kept: a prediction made
    // since the store last kept one counts as soon as it is made.
    /// Each logged kind's day-ahead precision at the clock's time, or the log's failure; called in a
    /// job of the queue.
    func precisionNow() async -> Result<[PainKind.Category: DayAheadPrecision], any Error> {
        let now = clock.now
        let entries: [MigraineEntry]
        do {
            entries = try await migraineLog.entries(in: DateInterval(start: .distantPast, end: now)).execute()
        } catch {
            return .failure(error)
        }
        let read = await storedModels()
        let kinds = Dictionary(grouping: entries, by: \.kind.category)
        return .success(Dictionary(uniqueKeysWithValues: kinds.map { kind, kindEntries in
            let predictions = (lastAlerts[kind] ?? read.models[kind]?.alert)?.predictions ?? DayAheadPredictions()
            return (kind, DayAheadPrecision(scores: predictions.scored(against: kindEntries.map(\.start), at: now), calendar: calendar))
        }))
    }
}
