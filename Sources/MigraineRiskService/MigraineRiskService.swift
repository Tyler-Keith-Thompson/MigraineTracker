import Afluent
import BarometerService
import CalendarService
import DependencyInjection
import Foundation
import HealthService
import MigraineLog
import MigrainePrediction
import Mockable
import os
import PressureHistory
import Synchronization
import TrainingSetModule

/// The risk of each kind of pain the person logs for the next 24 hours, worked out on the device from
/// the pressure history and the log, and a notification when one turns high.
///
/// **One model a kind.** Each kind of pain the log holds (a ``/MigraineLog/PainKind/Category``: joint
/// pain anywhere is one, another kind's name is compared without regard to case or whitespace) has a
/// model of its own, which learns when that kind follows the weather from that kind's entries alone.
/// Another kind counted with it would teach it the wrong thing.
///
/// **Fitting.** A kind's model learns from the examples (``/TrainingSetModule/TrainingSet``) of the
/// year of hours before the last whole hour less a day: the examples of the last day before now
/// could still be followed by an entry, so their labels aren't known yet. It is fitted again when
/// that span moves on, once an hour, when the number of that kind's entries changes, and when the
/// model kept was fitted to other features than this version's, keeping its alert record. The models
/// are kept sealed in ``MigraineModelStore``. The examples, and the features the risk is worked out
/// from, carry the calendar's load and the Health data the person lets the app read
/// (``/HealthService/HealthService/healthSamples(in:)``), each read as it is needed and never kept;
/// Health that can't be read is left out, and a model fitted without it is fitted again next time.
///
/// **The risk** of a kind is its model's for the features of the newest whole hour in the three hours
/// up to now that has a weather reading; with none, there's no risk to tell. Until
/// ``/MigrainePrediction/MigrainePredictor/migrainesNeeded`` entries of the kind are logged, or while
/// the history holds too few hours before them, no model is fitted for it and there is no risk
/// either: its assessment is ``/MigrainePrediction/RiskAssessment/insufficientData(_:)``, saying
/// which, and no notification goes out for it. A model weighs the pressure alone until
/// ``/MigrainePrediction/MigrainePredictor/conditionFeaturesMigraines`` entries of its kind are logged.
///
/// **The notification.** When a kind's risk turns high, and no notification of that kind went out
/// in the day before (``/MigrainePrediction/HighRiskAlert``), and the person allows notifications,
/// one says so, naming the kind. Each kind has its own record, so one kind's notification doesn't
/// hold back another's. Nothing is pushed: the notification is local, and nothing leaves the device.
/// The record of the last risk and alert is kept with each kind's model, and the service remembers
/// the last one too, so a store that can't keep it doesn't notify again at every risk. When the
/// models kept can't be read for now (as before the device's first unlock) and the service
/// remembers no record of some kind, no notification of any kind goes out, and no model is kept: the
/// record it can't read may say one went out within the day, and a notification of another kind
/// would be remembered only until the app quits.
///
/// Every risk is worked out one at a time, in the order asked for, so two can't both decide to
/// notify.
@Mockable
public protocol MigraineRiskService: Sendable {
    /// The risk of each kind now, then each one worked out after it, until the task is cancelled.
    ///
    /// Each call works out the risks again, so a screen that calls it when it appears, and when the
    /// person logs or removes an entry, shows the risks of what the log holds then. Its first value
    /// is the one worked out for the call, after every one asked for before it; one worked out
    /// before it, perhaps for the log as it was, isn't given.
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
}

// A queue rather than an actor: working out a risk awaits the stores, and an actor would let a
// second one start at each await and read the alert record before the first had written it.
// A subject fans each risk out to every screen and the watch's report, which subscribe before they
// ask, as the weather fill's readings are.
struct _MigraineRiskService: MigraineRiskService {
    private static let logger = Logger(subsystem: "MigraineRiskService", category: "MigraineRiskService")
    @ConstructorInjected(Container.pressureHistoryStore) private var history: PressureHistoryStore
    @ConstructorInjected(Container.migraineLogStore) private var migraineLog: MigraineLogStore
    @ConstructorInjected(Container.migraineLogClock) private var clock: WallClock
    @ConstructorInjected(Container.migraineModelStore) private var modelStore: MigraineModelStore
    @ConstructorInjected(Container.migraineRiskNotifications) private var notifications: LocalNotifications
    @ConstructorInjected(Container.calendarService) private var calendarService: CalendarService
    @ConstructorInjected(Container.healthService) private var healthService: HealthService
    @ConstructorInjected(Container.migraineRiskCalendar) private var calendar: Calendar
    private let queue = SerialTaskQueue()
    private let assessments = PassthroughSubject<RiskAssessments<PainKind.Category>>()
    private let lastAlerts = LastAlertRecords()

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

    func run(after stored: SubjectSubscription<[PressureReading]>) async {
        await assess()
        do {
            for try await _ in AsyncIteratorSequence(stored) {
                await assess()
            }
        } catch {
            Self.logger.debug("Working out the risk after each fill was cancelled")
        }
    }

    func notificationPermission() -> any AsynchronousUnitOfWork<NotificationPermission> {
        notifications.permission()
    }

    func requestNotificationPermission() -> any AsynchronousUnitOfWork<NotificationPermission> {
        notifications.requestPermission()
    }

    /// Works out the risks after every one asked for before them, and tells every subscriber.
    private func assess() async {
        let service = self
        // Only a queue cancelled as a whole throws here, which none is.
        _ = try? await serially { await service.assessAndTell() }
    }

    // Every risk goes through the one queue, so two can't both read the alert record before either
    // writes it and both notify. The queue's job runs to the end even when the caller is cancelled,
    // so the record is never left half written.
    /// Runs `job` after every job queued before it, and gives its result.
    private func serially<Result: Sendable>(_ job: @escaping @Sendable () async -> Result) async throws -> Result {
        try await queue.enqueue { await job() }
    }

    /// Works out the risks now and tells every subscriber; called in a job of the queue.
    private func assessAndTell() async -> RiskAssessments<PainKind.Category> {
        let assessments = await assessNow()
        self.assessments.send(assessments)
        return assessments
    }

    // Each kind in turn, in the categories' order, so their notifications go out in the same order
    // every time; the history is read at most once for every kind's fit and once for every kind's
    // features (HistoryReads), as both spans depend on the time alone.
    /// The risk of each kind now, with each kind's model fitted again first when it is out of date,
    /// the person notified of each that turned high, and the models kept.
    private func assessNow() async -> RiskAssessments<PainKind.Category> {
        let now = clock.now
        let entries: [MigraineEntry]
        do {
            entries = try await migraineLog.entries(in: DateInterval(start: .distantPast, end: now)).execute()
        } catch is CancellationError {
            Self.logger.debug("Working out the risk was cancelled")
            return .unavailable
        } catch let error as MigraineLogError {
            // Payload-free, so it names the failure and carries no entry.
            Self.logger.error("Reading the migraine log for the risk failed: \(String(describing: error), privacy: .public)")
            return .unavailable
        } catch {
            // Nothing else is thrown, but an error of unknown shape could carry a value.
            Self.logger.error("Reading the migraine log for the risk failed: \(String(describing: error), privacy: .private)")
            return .unavailable
        }
        // Newest first, so a kind of another name is keyed by the spelling the person used last.
        let kinds = Dictionary(grouping: entries.sorted { $0.start > $1.start }, by: \.kind.category)
        let read = await storedModels()
        let alerts = alertRecords(of: kinds.keys, in: read)
        var reads = HistoryReads(history: history, calendarService: calendarService, healthService: healthService, now: now, calendar: calendar)
        var assessments: [PainKind.Category: RiskAssessment] = [:]
        var kept: [PainKind.Category: StoredMigraineModel] = [:]
        for kind in kinds.keys.sorted() {
            let assessed = await assess(kind, entries: kinds[kind] ?? [], stored: read.models[kind], alert: alerts?[kind], reads: &reads)
            assessments[kind] = assessed.assessment
            kept[kind] = assessed.kept
        }
        if alerts != nil {
            await keep(kept, over: read.models)
        } else {
            Self.logger.notice("An alert record couldn't be read, so no model is kept")
        }
        return .assessed(assessments)
    }

    // Failing closed: a record that couldn't be read may say an alert went out within the day. While
    // any kind's is unknown, no model is kept, which would replace it with one that doesn't, so no
    // kind is notified either: a notification of a kind whose record is known would be remembered
    // only in memory, and sent again after a relaunch the same day.
    /// The alert record of each of `kinds`, the one the service remembers first, as it is the newest
    /// whether or not the store kept it; or `nil` when any kind's is unknown.
    private func alertRecords(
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

    /// The risk of `kind` at the time `reads` are for, from its `entries`, with its model fitted
    /// again first when `stored` is out of date, and the person notified when it turned high unless
    /// `alert`, the alert record, is `nil` for unknown; and what to keep for it when the models are
    /// kept.
    private func assess(
        _ kind: PainKind.Category,
        entries: [MigraineEntry],
        stored: StoredMigraineModel?,
        alert: HighRiskAlert?,
        reads: inout HistoryReads
    ) async -> KindAssessment {
        let now = reads.now
        do {
            let current = try await currentModel(stored: stored, alert: alert ?? HighRiskAlert(), entries: entries, reads: &reads)
            // What the history lacks comes before the weather: it says what the person can do to get
            // a risk at all, and needs no reading.
            let fitted: LogisticRegression
            switch current.predictor {
            case .insufficientData(let missing):
                return KindAssessment(assessment: .insufficientData(missing), kept: current.stored)
            case .logisticRegression(let regression):
                fitted = regression
            }
            guard let features = try await reads.recentFeatures() else {
                return KindAssessment(assessment: .noRecentWeather, kept: current.stored)
            }
            let risk = MigraineRisk(probability: fitted.probability(of: features), migrainesLogged: entries.count)
            guard let alert else {
                Self.logger.notice("An alert record couldn't be read, so no alert goes out")
                return KindAssessment(assessment: .risk(risk), kept: current.stored)
            }
            let sent = await notifyIfDue(alert, of: risk, kind: kind, at: now)
            let recorded = alert.recording(risk.level, at: now, sent: sent)
            lastAlerts[kind] = recorded
            return KindAssessment(assessment: .risk(risk), kept: current.stored.with(recorded))
        } catch {
            Self.log(error)
            // The one kept stays as it was, to be fitted again next time. With none kept, as when the
            // store can't be read for now but the service remembers the record, one without a
            // predictor holds the record, so it isn't lost when the models are kept, and is fitted
            // again next time too.
            let record = alert ?? HighRiskAlert()
            let kept = stored ?? StoredMigraineModel(predictor: nil, trainedThrough: .distantPast, migrainesLogged: entries.count, alert: record)
            return KindAssessment(assessment: .unavailable, kept: kept)
        }
    }

    /// Logs why reading the history for a risk failed.
    private static func log(_ error: any Error) {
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

    /// What the store holds: the models kept, or that they can't be read, now or ever.
    private func storedModels() async -> StoredModelsRead {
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

    /// `stored` when it holds a predictor fitted to the hours and the `entries` of the time `reads`
    /// are for, and the model fitted to them otherwise, with `alert` as its alert record (`stored` kept without Health).
    private func currentModel(
        stored: StoredMigraineModel?,
        alert: HighRiskAlert,
        entries: [MigraineEntry],
        reads: inout HistoryReads
    ) async throws -> CurrentModel {
        let trainedThrough = Self.wholeHour(before: reads.now).addingTimeInterval(-TimeInterval(TrainingSet.defaultHorizonInHours) * 60 * 60)
        if let stored, let predictor = stored.predictor, stored.trainedThrough == trainedThrough, stored.migrainesLogged == entries.count {
            return CurrentModel(predictor: predictor, stored: stored)
        }
        let predictor: MigrainePredictor
        if entries.count < MigrainePredictor.migrainesNeeded {
            // Nothing to read: with too few entries the predictor fits nothing.
            predictor = MigrainePredictor(examples: [], migrainesLogged: entries.count)
        } else {
            let hours = trainedThrough.addingTimeInterval(-Self.trainingSpan) ..< trainedThrough
            let trainingSet = try await reads.trainingSet(hours: hours, migraineStarts: entries.map(\.start))
            predictor = MigrainePredictor(examples: trainingSet.examples, migrainesLogged: entries.count)
            // Health that couldn't be read is left out of this risk alone: the one kept stays to be fitted again.
            guard !reads.fittedWithoutHealth else {
                return CurrentModel(predictor: predictor, stored: stored?.with(alert)
                    ?? StoredMigraineModel(predictor: nil, trainedThrough: .distantPast, migrainesLogged: entries.count, alert: alert))
            }
        }
        return CurrentModel(
            predictor: predictor,
            stored: StoredMigraineModel(predictor: predictor, trainedThrough: trainedThrough, migrainesLogged: entries.count, alert: alert)
        )
    }

    /// Notifies the person of `risk` of `kind` when `alert` says one is due at `now` and they
    /// allow it, and says whether a notification went out.
    private func notifyIfDue(_ alert: HighRiskAlert, of risk: MigraineRisk, kind: PainKind.Category, at now: Date) async -> Bool {
        guard alert.isDue(for: risk.level, at: now) else { return false }
        do {
            guard try await notifications.permission().execute() == .allowed else { return false }
            try await notifications.post(.highRisk(of: kind)).execute()
            return true
        } catch {
            Self.logger.error("Notifying of a high risk failed: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    /// Keeps `models` unless they are `stored`, the ones kept already; a failure is logged, and the
    /// models are fitted again next time.
    private func keep(_ models: [PainKind.Category: StoredMigraineModel], over stored: [PainKind.Category: StoredMigraineModel]) async {
        guard models != stored else { return }
        do {
            try await modelStore.keep(models).execute()
        } catch {
            Self.logger.error("Keeping the models failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// The whole hour of UTC at or before `date`.
    static func wholeHour(before date: Date) -> Date {
        Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 3_600).rounded(.down) * 3_600)
    }
}

extension Container {
    // Cached: the queue keeps every risk in order and the subject reaches every subscriber, which
    // two services would split.
    /// The risk of each kind of pain that the home screen shows, the watch's report carries (the
    /// main kind's), and the notifications tell of.
    public static let migraineRiskService = Factory(scope: .cached) { _MigraineRiskService() as MigraineRiskService }
}
