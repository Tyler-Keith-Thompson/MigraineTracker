import Afluent
import BarometerService
import DependencyInjection
import Foundation
import MigraineLog
import MigrainePrediction
import Mockable
import os
import PressureHistory
import Synchronization
import TrainingSetModule

/// The migraine risk for the next 24 hours, worked out on the device from the pressure history and
/// the migraine log, and a notification when it turns high.
///
/// **Fitting.** The model learns from the examples (``/TrainingSetModule/TrainingSet``) of the year
/// of hours before the last whole hour less a day: the examples of the last day before now could
/// still be followed by a migraine, so their labels aren't known yet. It is fitted again when that
/// span moves on, once an hour, when the number of migraines logged changes, and when the model kept
/// was fitted to other features than this version's, keeping its alert record. The model is kept
/// sealed in ``MigraineModelStore``.
///
/// **The risk** is the model's for the features of the newest whole hour in the three hours up to
/// now that has a weather reading; with none, there's no risk to tell. Until
/// ``/MigrainePrediction/MigrainePredictor/migrainesNeeded`` migraines are logged, or while the
/// history holds too few hours before them, no model is fitted and there is no risk either: the
/// assessment is ``/MigrainePrediction/RiskAssessment/insufficientData(_:)``, saying which, and no
/// notification goes out.
///
/// **The notification.** When the risk turns high, and no notification went out in the day before
/// (``/MigrainePrediction/HighRiskAlert``), and the person allows notifications, one says so. Nothing
/// is pushed: the notification is local, and nothing leaves the device. The record of the last risk
/// and alert is kept with the model, and the service remembers the last one too, so a store that
/// can't keep it doesn't notify again at every risk. When the model kept can't be read for now (as
/// before the device's first unlock) and the service remembers no record, no notification goes out:
/// the record it can't read may say one went out within the day.
///
/// Every risk is worked out one at a time, in the order asked for, so two can't both decide to
/// notify.
@Mockable
public protocol MigraineRiskService: Sendable {
    /// The risk now, then each risk worked out after it, until the task is cancelled.
    ///
    /// Each call works out the risk again, so a screen that calls it when it appears, and when the
    /// person logs or removes a migraine, shows the risk of what the log holds then. Its first risk
    /// is the one worked out for the call, after every one asked for before it; a risk worked out
    /// before it, perhaps for the log as it was, isn't given.
    ///
    /// - Returns: The risks, as they are worked out.
    func risks() -> AsyncStream<RiskAssessment>

    /// Works out the risk now, after every one asked for before it, telling every subscriber and
    /// notifying the person as ``risks()`` does, as work that runs when it is executed.
    ///
    /// For a background refresh, which mustn't tell the system it is done before the person is
    /// notified of a high risk.
    ///
    /// - Returns: Work that yields the risk worked out, and never throws but `CancellationError`.
    func assessment() -> any AsynchronousUnitOfWork<RiskAssessment>

    /// Works out the risk now, then again each time `stored` gives the readings a fill stored, until
    /// `stored` ends or the task is cancelled.
    ///
    /// Call it once, as the app launches, with a subscription made before it, so the person is told
    /// when the risk turns high whatever screen shows.
    ///
    /// - Parameter stored: The readings each weather fill stores.
    func run(after stored: SubjectSubscription<[PressureReading]>) async

    /// Whether the person allows notifications, as work that runs when it is executed.
    ///
    /// - Returns: Work that yields the permission and never throws but `CancellationError`.
    func notificationPermission() -> any AsynchronousUnitOfWork<NotificationPermission>

    /// Asks the person to allow the notification when the risk turns high, as work that runs when it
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
    private let queue = SerialTaskQueue()
    private let assessments = PassthroughSubject<RiskAssessment>()
    private let lastAlert = LastAlertRecord()

    // A year: enough hours of each season to learn from, at a cost that stops growing with the
    // history. Rejected: the whole history, which would read and fit more every year.
    /// How much of the history the model learns from.
    static let trainingSpan: TimeInterval = 365 * 24 * 60 * 60
    /// How far before an hour the history is read for its features: the 24-hour change's reading,
    /// and the half hour before it a weather reading may be taken.
    static let featureSpan: TimeInterval = 25 * 60 * 60
    // A risk is for the 24 hours after the hour it was worked out at, so one from features much older
    // than now would speak for a day that has partly gone. Three hours lets a fill or two be missed.
    /// How recent the hour the risk is worked out from must be.
    static let freshness: TimeInterval = 3 * 60 * 60

    func risks() -> AsyncStream<RiskAssessment> {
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

    func assessment() -> any AsynchronousUnitOfWork<RiskAssessment> {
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

    /// Works out the risk after every one asked for before it, and tells every subscriber.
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

    /// Works out the risk now and tells every subscriber; called in a job of the queue.
    private func assessAndTell() async -> RiskAssessment {
        let assessment = await assessNow()
        assessments.send(assessment)
        return assessment
    }

    /// The risk now, with the model fitted again first when it is out of date, and the person
    /// notified when it turned high.
    private func assessNow() async -> RiskAssessment {
        let now = clock.now
        do {
            // Migraines alone: the model learns when a migraine follows the weather, and another kind
            // of pain counted as one would teach it the wrong thing.
            let migraines = try await migraineLog.entries(in: DateInterval(start: .distantPast, end: now)).execute()
                .filter { $0.kind == .migraine }
            let read = await storedModel()
            let stored = read.model
            // The one remembered first: it is the newest, whether or not the store kept it.
            let alert = lastAlert.record ?? read.alert
            let current = try await currentModel(stored: stored, alert: alert ?? HighRiskAlert(), migraines: migraines, now: now)
            let model = current.stored
            // What the history lacks comes before the weather: it says what the person can do to get
            // a risk at all, and needs no reading.
            let fitted: LogisticRegression
            switch current.predictor {
            case .insufficientData(let missing):
                if alert != nil {
                    await keep(model, over: stored)
                }
                return .insufficientData(missing)
            case .logisticRegression(let regression):
                fitted = regression
            }
            let recent = try await history.entries(in: DateInterval(start: now.addingTimeInterval(-Self.featureSpan), end: now)).execute()
            let hours = now.addingTimeInterval(-Self.freshness) ..< now.addingTimeInterval(1)
            guard let features = try TrainingSet(entries: recent, migraineStarts: [], hours: hours).examples.last?.features else {
                if alert != nil {
                    await keep(model, over: stored)
                }
                return .noRecentWeather
            }
            let probability = fitted.probability(of: features)
            let risk = MigraineRisk(probability: probability, migrainesLogged: migraines.count)
            // Failing closed: the record that couldn't be read may say an alert went out within the
            // day, and keeping a model now would replace it with one that doesn't.
            guard let alert else {
                Self.logger.notice("The alert record couldn't be read, so no alert goes out and nothing is kept")
                return .risk(risk)
            }
            let sent = await notifyIfDue(alert, of: risk, at: now)
            let recorded = alert.recording(risk.level, at: now, sent: sent)
            lastAlert.record = recorded
            await keep(model.with(recorded), over: stored)
            return .risk(risk)
        } catch is CancellationError {
            Self.logger.debug("Working out the risk was cancelled")
        } catch let error as PressureHistoryError {
            // Payload-free, so it names the failure and carries no reading.
            Self.logger.error("Reading the history for the risk failed: \(String(describing: error), privacy: .public)")
        } catch let error as MigraineLogError {
            Self.logger.error("Reading the migraine log for the risk failed: \(String(describing: error), privacy: .public)")
        } catch {
            // Nothing else is thrown, but an error of unknown shape could carry a value.
            Self.logger.error("Working out the risk failed: \(String(describing: error), privacy: .private)")
        }
        return .unavailable
    }

    /// What the store holds: the model kept or none, or that it can't be read, now or ever.
    private func storedModel() async -> StoredModelRead {
        do {
            return .read(try await modelStore.model().execute())
        } catch let error as MigraineModelStoreError where error.losesTheModel {
            Self.logger.notice("The stored model can never be opened, so it is fitted again: \(String(describing: error), privacy: .public)")
            return .lost
        } catch {
            Self.logger.notice("Reading the stored model failed for now, so it is fitted again: \(String(describing: error), privacy: .public)")
            return .unreadable
        }
    }

    /// `stored` when it holds a predictor fitted to the hours and the migraines of now, and the model
    /// fitted to them otherwise, with `alert` as its alert record.
    private func currentModel(
        stored: StoredMigraineModel?,
        alert: HighRiskAlert,
        migraines: [MigraineEntry],
        now: Date
    ) async throws -> CurrentModel {
        let trainedThrough = Self.wholeHour(before: now).addingTimeInterval(-TimeInterval(TrainingSet.defaultHorizonInHours) * 60 * 60)
        if let stored, let predictor = stored.predictor, stored.trainedThrough == trainedThrough, stored.migrainesLogged == migraines.count {
            return CurrentModel(predictor: predictor, stored: stored)
        }
        let predictor: MigrainePredictor
        if migraines.count < MigrainePredictor.migrainesNeeded {
            // Nothing to read: with too few migraines the predictor fits nothing.
            predictor = MigrainePredictor(examples: [], migrainesLogged: migraines.count)
        } else {
            let hours = trainedThrough.addingTimeInterval(-Self.trainingSpan) ..< trainedThrough
            let span = DateInterval(start: hours.lowerBound.addingTimeInterval(-Self.featureSpan), end: hours.upperBound)
            let entries = try await history.entries(in: span).execute()
            let trainingSet = try TrainingSet(entries: entries, migraineStarts: migraines.map(\.start), hours: hours)
            predictor = MigrainePredictor(examples: trainingSet.examples, migrainesLogged: migraines.count)
        }
        return CurrentModel(
            predictor: predictor,
            stored: StoredMigraineModel(predictor: predictor, trainedThrough: trainedThrough, migrainesLogged: migraines.count, alert: alert)
        )
    }

    /// Notifies the person of `risk` when `alert` says one is due at `now` and they allow it, and
    /// says whether a notification went out.
    private func notifyIfDue(_ alert: HighRiskAlert, of risk: MigraineRisk, at now: Date) async -> Bool {
        guard alert.isDue(for: risk.level, at: now) else { return false }
        do {
            guard try await notifications.permission().execute() == .allowed else { return false }
            try await notifications.post(.highRisk).execute()
            return true
        } catch {
            Self.logger.error("Notifying of a high risk failed: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    /// Keeps `model` unless it is `stored`, the one kept already; a failure is logged, and the model
    /// is fitted again next time.
    private func keep(_ model: StoredMigraineModel, over stored: StoredMigraineModel?) async {
        guard model != stored else { return }
        do {
            try await modelStore.keep(model).execute()
        } catch {
            Self.logger.error("Keeping the model failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// The whole hour of UTC at or before `date`.
    static func wholeHour(before date: Date) -> Date {
        Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 3_600).rounded(.down) * 3_600)
    }
}

/// The predictor the risk is worked out with, and the stored model that holds it.
private struct CurrentModel {
    // Apart from the stored model, whose predictor may be missing, so the risk is never worked out
    // with none.
    /// The predictor fitted to the hours and the migraines of now.
    let predictor: MigrainePredictor
    /// The model to keep, holding ``predictor``.
    let stored: StoredMigraineModel
}

/// What reading the stored model came to.
private enum StoredModelRead {
    /// The model kept, or `nil` when none is.
    case read(StoredMigraineModel?)
    /// A model is kept that can never be opened: as good as none, and the next one kept replaces it.
    case lost
    /// The model kept couldn't be read for now, as before the device's first unlock.
    case unreadable

    /// The model kept, or `nil` when there is none to use, which fits it again.
    var model: StoredMigraineModel? {
        switch self {
        case .read(let model): model
        case .lost, .unreadable: nil
        }
    }

    /// The alert record kept, a new one when there is none or it is lost, or `nil` when it couldn't
    /// be read for now.
    var alert: HighRiskAlert? {
        switch self {
        case .read(let model): model?.alert ?? HighRiskAlert()
        case .lost: HighRiskAlert()
        case .unreadable: nil
        }
    }
}

extension MigraineModelStoreError {
    // A file sealed under another key, changed, or whose key is lost or won't unwrap stays that way;
    // one that couldn't be read before the first unlock, or whose key couldn't be had then, reads
    // later.
    /// Whether the model kept can never be opened.
    fileprivate var losesTheModel: Bool {
        switch self {
        case .wrongDataKey, .damaged, .missingDataKey, .cannotUnwrapDataKey:
            return true
        case .cannotRead, .cannotSave, .dataKeyUnavailable:
            return false
        }
    }
}

// A Mutex rather than an actor: only the queue's jobs read and write it, one at a time, so it needs
// no hops, only to be Sendable. A class so the service's copies share it.
/// The alert record of the last risk worked out, for when the store couldn't keep it or can't give
/// it back.
private final class LastAlertRecord: Sendable {
    private let value = Mutex<HighRiskAlert?>(nil)

    /// The record, or `nil` before the first risk was recorded.
    var record: HighRiskAlert? {
        get { value.withLock { $0 } }
        set { value.withLock { $0 = newValue } }
    }
}

extension LocalNotification {
    // The words say what the risk is and what it comes from, never what to do about it (charter N3).
    /// The notification that the risk turned high.
    static let highRisk = LocalNotification(
        identifier: "highMigraineRisk",
        title: "High migraine risk",
        body: "The air pressure is changing in a way linked to migraines. The risk is high for the next 24 hours."
    )
}

extension Container {
    // Cached: the queue keeps every risk in order and the subject reaches every subscriber, which
    // two services would split.
    /// The migraine risk the home screen shows, the watch's report carries, and the notification
    /// tells of.
    public static let migraineRiskService = Factory(scope: .cached) { _MigraineRiskService() as MigraineRiskService }
}
