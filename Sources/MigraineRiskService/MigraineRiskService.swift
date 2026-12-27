import Afluent
import BarometerService
import CalendarService
import Clocks
import DependencyInjection
import Foundation
import HealthService
import Hunches
import LocalNotificationsModule
import LocationService
import MigraineLog
import MigrainePrediction
import Mockable
import os
import PressureHistory
import PressureUnits
import Synchronization
import TrainingSetModule
import WatchMovement
import WeatherHistory

/// The risk of each kind of pain the person logs for the next 24 hours, worked out on the device from
/// the pressure history and the log, and a notification when one turns high.
///
/// **One model a kind.** Each kind of pain the log holds (a ``/MigraineLog/PainKind/Category``: joint
/// pain anywhere is one, another kind's name is compared without regard to case or whitespace) has a
/// model of its own, which learns when that kind follows the weather from that kind's entries alone.
/// Another kind counted with it would teach it the wrong thing; what another kind says of this one,
/// such as a headache some hours before a migraine, the model learns from its features.
///
/// **Fitting.** A kind's model learns from the examples (``/TrainingSetModule/TrainingSet``) of the
/// year of hours before the last whole hour less a day: the examples of the last day before now
/// could still be followed by an entry, so their labels aren't known yet. It is fitted again when
/// that span moves on, once an hour, when that kind's entries or the app's switches for the calendar,
/// Health or the medications change, and when the model kept was fitted to other features than this
/// version's, keeping its alert record. The models
/// are kept sealed in ``MigraineModelStore``. The examples, and the features the risk is worked out
/// from, carry the calendar's load and the Health data the person lets the app read
/// (``/HealthService/HealthService/healthSamples(in:)``), each read as it is needed and never kept;
/// Health that can't be read is left out, and a model fitted without it is fitted again next time.
///
/// **The risk** of a kind is its model's for the features of the newest whole hour in the three hours
/// up to now that has a weather reading; with none, there's no risk to tell. A kind's model is
/// fitted from its first entry, unless the history holds too few hours, when there's no risk either
/// (``/MigrainePrediction/RiskAssessment/insufficientData(_:)``) and no notification. It learns from
/// the hours since the person's earliest entry of any kind, and an earlier hour only when an entry
/// of its kind followed it (``/MigrainePrediction/MigrainePredictor/trainable(_:loggingStart:)``).
/// From its first fit a model weighs all the app knows of an hour: the pressure and the day after it,
/// the rest of the weather, the air, the calendar, Health, the watch's movement, and what the person
/// had logged by then, of every kind, with the triggers they noted. For the risk, that is all the log
/// holds now, so a headache logged a minute ago counts at once. Entries of the kind within a day of an
/// attack's first are one attack (``/TrainingSetModule/PainLog/attackWindow``). A No the person gave to
/// a question about the kind makes the hours it speaks for count more in the fit, and a long stretch
/// with no entry and no answer less (``/TrainingSetModule/PainLog/weight(at:label:horizonInHours:)``).
/// Answers that can't be read for now are left out, and a model fitted without them is fitted again
/// next time.
///
/// **The match.** Each risk carries how the weather around now, the day before it from the history and
/// the day after from the weather source's forecast at the last place the weather fill knows,
/// compares with the weather around each of the kind's episodes (``/MigrainePrediction/MigraineMatch``),
/// which explains the risk in the person's own terms. A forecast that can't be read is left out:
/// the risk is still worked out, its hours ahead missing.
///
/// **The notification.** Being told a migraine is on its way can bring one on, so when a kind's risk
/// turns high, at least an early sign (``/MigrainePrediction/HighRiskAlert``), the person is asked
/// whether it is here ("Are you having a migraine?", ``/RiskQuestionModule/RiskQuestion``), with
/// Yes and No they answer from the lock screen
/// (``/RiskQuestionModule/RiskQuestionAnswerHandler``): at most once a day for each kind, never in
/// the 12 hours after an entry of the kind, and never in the person's quiet hours
/// (``QuietHoursPreference``). A high risk inside them is asked about once they end ("Did you have a
/// migraine around 2 AM?"), unless an entry came overnight or a question went out in the day
/// before. Each hour a kind's risk is high with the forecast read is a day-ahead prediction, scored
/// silently against the entries of the day after it; a kind whose newest 20 or more, on 10 days or
/// more, are right 9 times in 10 (``/MigrainePrediction/DayAheadPrecision``) warns ahead instead
/// ("High migraine risk"), while the forecast was read, and asks again as soon as that slips.
/// Nothing is pushed: the notification is local, and nothing leaves the device. The record of the
/// last risk, question and predictions is kept with each kind's model, and the service remembers the
/// last one too, so a store that can't keep it doesn't ask again at every risk. A person who
/// turned on ``MatchNotificationPreference`` is told the same way, once a day at most for each kind,
/// when the weather comes to match one of that kind's episodes. When the
/// models kept can't be read for now (as before the device's first unlock) and the service
/// remembers no record of some kind, no notification of any kind goes out, and no model is kept: the
/// record it can't read may say one went out within the day, and a notification of another kind
/// would be remembered only until the app quits. With ``HunchNotificationPreference`` on, a hunch
/// that held in the last 3 hours or holds in the forecast's next 12 is told of once a day at most;
/// none while that record can't be read. Neither goes out in the quiet hours, and the forecast is
/// read 24 hours ahead at most for every notification.
///
/// Every risk is worked out one at a time, in the order asked for, so two can't both decide to
/// notify. A risk asked for while nothing it is worked out from has changed since the last (the
/// log's and the history's revisions, the whole hour, the calendar's time zone and its locale's
/// region, the calendar and Health access and switches, the match notification switch, and the hunches while
/// their notification is on) is the last one given again, with no read and no notification; one
/// that failed in part, was fitted without the Health data or the No answers, or was worked out without the recent
/// Health data or a forecast that couldn't be read or didn't answer in time, is always worked out
/// again. A Health read that leaves out the same kinds or doses as the last that left something out
/// counts as complete, so a kind HealthKit can never read costs one fit again rather than every
/// one.
@Mockable
public protocol MigraineRiskService: Sendable {
    /// The risk of each kind now, then each one worked out after it, until the task is cancelled.
    ///
    /// Each call works out the risks again unless nothing they are worked out from has changed since
    /// the last: the log, the history, the whole hour, the time zone and region the days are counted
    /// in, the watch's hours of movement, what the person lets the app read and whether they asked to be told of a match. Then the
    /// last risks are given at once. So a screen that calls it when it appears, and when the person
    /// logs or removes an entry, shows the risks of what the log holds then. Its first value is the
    /// one given for the call, after every one asked for before it; one given before it, perhaps for
    /// the log as it was, isn't.
    ///
    /// - Returns: The risks, as they are worked out.
    func risks() -> AsyncStream<RiskAssessments<PainKind.Category>>

    /// Works out the risk of each kind now, after every one asked for before it, telling every
    /// subscriber and notifying the person as ``risks()`` does, as work that runs when it is executed.
    ///
    /// For a background refresh, which mustn't tell the system it is done before the person is
    /// notified of a high risk.
    ///
    /// - Returns: Work that yields the risks worked out, and never throws but `CancellationError`.
    func assessment() -> any AsynchronousUnitOfWork<RiskAssessments<PainKind.Category>>

    /// The risk last worked out for `kind` since the app launched and when, given at once, while another
    /// is being worked out too.
    ///
    /// It may be out of date, or have been worked out without a forecast that couldn't be read, so it is
    /// only for a caller that can't wait for ``assessment()``, which says how old it is. Neither
    /// ``assessment()`` nor ``risks()`` gives it for that reason.
    ///
    /// - Parameter kind: The kind of pain.
    /// - Returns: The risk and when it was worked out, or `nil` when none was, or when the log no longer
    ///   holds what a risk of the kind needs.
    func lastRisk(of kind: PainKind.Category) -> WorkedOutRisk?

    /// Works out the risks now, then again each time `stored` gives the readings a fill stored,
    /// until `stored` ends or the task is cancelled.
    ///
    /// Call it once, as the app launches, with a subscription made before it, so the person is told
    /// when a risk turns high whatever screen shows.
    ///
    /// - Parameter stored: The readings each weather fill stores.
    func run(after stored: SubjectSubscription<[PressureReading]>) async

    /// Whether the person allows notifications, as work that runs when it is executed.
    ///
    /// - Returns: Work that yields the permission and never throws but `CancellationError`.
    func notificationPermission() -> any AsynchronousUnitOfWork<NotificationPermission>

    /// Asks the person to allow the notification when a risk turns high, as work that runs when it
    /// is executed. The system asks only the first time; after that this gives their answer.
    ///
    /// - Returns: Work that yields the permission once the person answered, and never throws but
    ///   `CancellationError`.
    func requestNotificationPermission() -> any AsynchronousUnitOfWork<NotificationPermission>

    /// How right each kind's day-ahead predictions have been, and so whether its notification asks
    /// or warns ahead, after every risk asked for before it, as work that runs when it is executed.
    ///
    /// - Returns: Work that yields each logged kind's precision, and throws a
    ///   ``/MigraineLog/MigraineLogError`` when the log can't be read, or `CancellationError`.
    func dayAheadPrecision() -> any AsynchronousUnitOfWork<[PainKind.Category: DayAheadPrecision]>
}

// A queue rather than an actor: working out a risk awaits the stores, and an actor would let a
// second one start at each await and read the alert record before the first had written it.
// A subject fans each risk out to every screen and the watch's report, which subscribe before they
// ask, as the weather fill's readings are.
struct _MigraineRiskService: MigraineRiskService {
    // Internal rather than private, as are most properties below: the extensions in files of their
    // own, which keep this file under the length limit, log, notify and read through them. The unit
    // preferences rather than their units, so a hunch's words take the person's latest pick.
    static let logger = Logger(subsystem: "MigraineRiskService", category: "MigraineRiskService")
    @ConstructorInjected(Container.pressureHistoryStore) var history: PressureHistoryStore
    @ConstructorInjected(Container.migraineLogStore) var migraineLog: MigraineLogStore
    @ConstructorInjected(Container.migraineLogClock) var clock: WallClock
    @ConstructorInjected(Container.migraineModelStore) var modelStore: MigraineModelStore
    @ConstructorInjected(Container.localNotifications) var notifications: LocalNotifications
    @ConstructorInjected(Container.calendarService) var calendarService: CalendarService
    @ConstructorInjected(Container.healthService) var healthService: HealthService
    @ConstructorInjected(Container.movementHourStore) var movementStore: MovementHourStore
    let dataUseSwitches = DataUseSwitches()
    @ConstructorInjected(Container.locationService) var locationService: LocationService
    @ConstructorInjected(Container.weatherForecastService) var forecastService: WeatherForecastService
    @ConstructorInjected(Container.matchNotificationPreference) var matchNotification: MatchNotificationPreference
    @ConstructorInjected(Container.hunchNotificationPreference) var hunchNotification: HunchNotificationPreference
    @ConstructorInjected(Container.quietHoursPreference) var quietHoursPreference: QuietHoursPreference
    @ConstructorInjected(Container.hunchStore) var hunchStore: HunchStore
    @ConstructorInjected(Container.pressureUnitPreference) var pressureUnitPreference: PressureUnitPreference
    @ConstructorInjected(Container.temperatureUnitPreference) var temperatureUnitPreference: TemperatureUnitPreference
    @ConstructorInjected(Container.migraineRiskCalendar) var calendar: Calendar
    @ConstructorInjected(Container.migraineRiskClock) var waitClock: AnyClock<Duration>
    private let queue = SerialTaskQueue()
    private let assessments = PassthroughSubject<RiskAssessments<PainKind.Category>>()
    let lastAlerts = LastAlertRecords()
    let lastHunchAlerts = LastHunchAlerts()
    private let lastAssessment = LastAssessment()
    let lastRisks = LastRisks()
    let lastHealthReadGaps = LastHealthReadGaps()

    // A year: enough hours of each season to learn from, at a cost that stops growing with the
    // history. Rejected: the whole history, which would read and fit more every year.
    /// How much of the history the model learns from.
    static let trainingSpan: TimeInterval = 365 * 24 * 60 * 60
    /// How far before an hour the history is read for its features: the 72 hours the travel looks
    /// back over, and the half hour before them a reading may be taken.
    static let featureSpan: TimeInterval = 73 * 60 * 60
    // A risk is for the 24 hours after the hour it was worked out at, so one from features much older
    // than now would speak for a day that has partly gone. Three hours lets a fill or two be missed.
    /// How recent the hour the risk is worked out from must be.
    static let freshness: TimeInterval = 3 * 60 * 60

    func risks() -> AsyncStream<RiskAssessments<PainKind.Category>> {
        let service = self
        return AsyncStream { continuation in
            let task = Task {
                do {
                    // Subscribed in the job, just before its risk is worked out, so that risk is the
                    // first the stream gives, and one a job queued before it sent isn't given.
                    let later = try await service.serially {
                        let later = service.assessments.makeSubscription()
                        _ = await service.assessAndTell()
                        return later
                    }
                    for try await assessment in AsyncIteratorSequence(later) {
                        continuation.yield(assessment)
                    }
                } catch {
                    Self.logger.debug("Following the risk was cancelled")
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    func assessment() -> any AsynchronousUnitOfWork<RiskAssessments<PainKind.Category>> {
        let service = self
        return DeferredTask { try await service.serially { await service.assessAndTell() } }
    }

    // Every risk goes through the one queue, so two can't both read the alert record before either
    // writes it and both notify. The queue's job runs to the end even when the caller is cancelled,
    // so the record is never left half written.
    /// Runs `job` after every job queued before it, and gives its result.
    func serially<Result: Sendable>(_ job: @escaping @Sendable () async -> Result) async throws -> Result {
        try await queue.enqueue { await job() }
    }

    // Given again while nothing they were worked out from has changed (RiskInputs), as Home asks
    // each time it appears: working them out reads a year of the history for the match, which on a
    // phone takes seconds. Kept only when every kind's risk was worked out and every model kept, so
    // a failure, a record that couldn't be read, a fit without Health, movement or the No answers, or a recent example
    // without either or a forecast that failed or timed out is tried again next time, as before. No place
    // known for the forecast still counts as settled: only a located reading, which changes the
    // history's revision, could change that. Rejected: keeping a risk for a fixed time (a new entry
    // or reading would wait it out), and comparing what the stores hold (reading them is the cost).
    /// Works out the risks now, or gives those worked out last when nothing they were worked out
    /// from has changed since, and tells every subscriber; called in a job of the queue.
    func assessAndTell() async -> RiskAssessments<PainKind.Category> {
        let now = clock.now
        let inputs = await inputs(at: now)
        let assessments: RiskAssessments<PainKind.Category>
        if let kept = lastAssessment.assessments(from: inputs) {
            Self.logger.debug("Nothing the risk is worked out from changed, so the last one is given again")
            assessments = kept
        } else {
            let stage = timing.begin("Working out the risk")
            let outcome = await assessNow(at: now)
            timing.end(stage)
            // One worked out in part isn't kept, and leaves the one kept before, whose inputs differ
            // from these and which still answers for them should they come back.
            if outcome.isSettled {
                lastAssessment.keep(outcome.assessments, from: inputs)
            }
            lastRisks.record(outcome.assessments, at: now)
            assessments = outcome.assessments
        }
        self.assessments.send(assessments)
        return assessments
    }

    // Each kind in turn, in the categories' order, so their notifications go out in the same order
    // every time; the history is read at most once for every kind's fit and once for every kind's
    // features (HistoryReads), as both spans depend on the time alone.
    /// The risk of each kind at `now`, with each kind's model fitted again first when it is out of
    /// date, the person notified of each that turned high, and the models kept; and whether they
    /// may be given again until what they were worked out from changes.
    private func assessNow(at now: Date) async -> AssessmentOutcome {
        let entries: [MigraineEntry]
        do {
            let stage = timing.begin("Reading the log for the risk")
            defer { timing.end(stage) }
            entries = try await migraineLog.entries(in: DateInterval(start: .distantPast, end: now)).execute()
        } catch is CancellationError {
            Self.logger.debug("Working out the risk was cancelled")
            return AssessmentOutcome(assessments: .unavailable, isSettled: false)
        } catch let error as MigraineLogError {
            // Payload-free, so it names the failure and carries no entry.
            Self.logger.error("Reading the migraine log for the risk failed: \(String(describing: error), privacy: .public)")
            return AssessmentOutcome(assessments: .unavailable, isSettled: false)
        } catch {
            // Nothing else is thrown, but an error of unknown shape could carry a value.
            Self.logger.error("Reading the migraine log for the risk failed: \(String(describing: error), privacy: .private)")
            return AssessmentOutcome(assessments: .unavailable, isSettled: false)
        }
        // Newest first, so a kind of another name is keyed by the spelling the person used last.
        let newestFirst = entries.sorted { $0.start > $1.start }
        let kinds = Dictionary(grouping: newestFirst, by: \.kind.category)
        let modelsRead = timing.begin("Reading the stored models")
        let read = await storedModels()
        timing.end(modelsRead)
        let alerts = alertRecords(of: kinds.keys, in: read)
        var reads = historyReads(at: now)
        var assessments: [PainKind.Category: RiskAssessment] = [:]
        var kept: [PainKind.Category: StoredMigraineModel] = [:]
        let loggingStart = entries.loggingStart ?? now
        for kind in kinds.keys.sorted() {
            let log = KindLog(kind, in: newestFirst, loggingStart: loggingStart)
            let assessed = await assess(kind, log: log, stored: read.models[kind], alert: alerts?[kind], reads: &reads)
            assessments[kind] = assessed.assessment
            kept[kind] = assessed.kept
        }
        var keptAll = false
        if alerts != nil {
            keptAll = await keep(kept, over: read.models)
        } else {
            Self.logger.notice("An alert record couldn't be read, so no model is kept")
        }
        // After the models are kept, which the hunches' record is sealed beside but never waits on.
        let isSettled = await notifyOfHunches(at: now, reads: &reads) && keptAll && !reads.fittedWithoutHealth
            && !reads.fittedWithoutMovement && !reads.negativeAnswers.wereLeftOut && !reads.recentLeftOutAFailedRead
            && !assessments.values.contains(.unavailable)
            // A switch flipped during the pass leaves what it read under either value.
            && dataUseSwitches.now == reads.dataUse
        return AssessmentOutcome(assessments: .assessed(assessments), isSettled: isSettled)
    }

    /// The risk of `kind` at the time `reads` are for, from its `log`, with its model fitted again
    /// first when `stored` is out of date, and the person notified when it turned high unless
    /// `alert`, the alert record, is `nil` for unknown; and what to keep for it when the models are
    /// kept.
    private func assess(
        _ kind: PainKind.Category,
        log: KindLog,
        stored: StoredMigraineModel?,
        alert: HighRiskAlert?,
        reads: inout HistoryReads
    ) async -> KindAssessment {
        let now = reads.now
        do {
            let current = try await currentModel(stored: stored, alert: alert ?? HighRiskAlert(), log: log, reads: &reads)
            // What the history lacks comes before the weather: it says what the person can do to get
            // a risk at all, and needs no reading.
            let fitted: BayesianLogisticRegression
            switch current.predictor {
            case .insufficientData(let missing):
                return KindAssessment(assessment: .insufficientData(missing), kept: current.stored)
            case .bayesianLogisticRegression(let regression):
                fitted = regression
            }
            guard let example = try await reads.recentExample() else {
                return KindAssessment(assessment: .noRecentWeather, kept: current.stored)
            }
            let matchStage = timing.begin("Matching the weather with the episodes")
            defer { timing.end(matchStage) }
            let match = try await reads.match(
                episodeStarts: log.entries.map(\.start),
                hours: Self.trainingHours(at: now),
                loggingStart: log.loggingStart
            )
            let assessing = timing.begin("Assessing the risk")
            let features = example.features.reading(log.painLog, now: now)
            let risk = fitted.risk(of: features, migrainesLogged: log.entries.count).matching(match)
            timing.end(assessing)
            guard let alert else {
                Self.logger.notice("An alert record couldn't be read, so no alert goes out")
                return KindAssessment(assessment: .risk(risk), kept: current.stored)
            }
            let prompted = await prompting(alert, of: risk, kind: kind, log: log, reads: reads)
            let recorded = await recordingMatch(match, of: kind, at: now, in: prompted)
            lastAlerts[kind] = recorded
            return KindAssessment(assessment: .risk(risk), kept: current.stored.with(recorded))
        } catch {
            Self.log(error)
            // The one kept stays as it was, to be fitted again next time. With none kept, as when the
            // store can't be read for now but the service remembers the record, one without a
            // predictor holds the record, so it isn't lost when the models are kept, and is fitted
            // again next time too.
            let record = alert ?? HighRiskAlert()
            let kept = stored ?? StoredMigraineModel(predictor: nil, trainedThrough: .distantPast, migrainesLogged: log.entries.count, alert: record)
            return KindAssessment(assessment: .unavailable, kept: kept)
        }
    }
}
