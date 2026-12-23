import Afluent
import DependencyInjection
import Foundation
import HealthService
import MigraineLog
import MigraineLogging
import Mockable
import os

// A seam of its own, apart from the risk service: the app's notification delegate calls it when the
// person taps Yes or No, maybe with the app in the background or the device locked, and a test of the
// delegate's wiring replaces it.
/// What the person's answer to a risk question does: Yes logs an entry of the kind and copies it to
/// Apple Health, the same way the one-tap button does; No keeps a confirmed "not having one" at the
/// hour asked about, sealed with the models.
@Mockable
public protocol RiskQuestionAnswerHandler: Sendable {
    /// Acts on `answer`, as work that runs when it is executed.
    ///
    /// A Yes to a question about now starts the entry when the question was asked, if the person
    /// answered within ``RiskQuestionAnswer/liveStartWindow``, and when they
    /// answered otherwise; a Yes to a question about the night starts it at the time asked about.
    /// A Yes logs nothing when the log already holds an entry of the kind that started within
    /// ``RiskQuestionAnswer/duplicateWindow`` of that start, either side, as when the person logged it
    /// themselves before answering, or when the same answer arrives again: each question names its
    /// entry, so two of the same answer at once log it once.
    /// A migraine or headache goes to Health once the log has it, unless the person was never asked
    /// for access there, when the next copy the app makes in front takes it.
    ///
    /// - Parameter answer: The person's answer.
    /// - Returns: Work that acts on it, and throws a ``/MigraineLog/MigraineLogError`` when the entry
    ///   couldn't be logged, a ``MigraineModelStoreError`` or the data key's errors when the No couldn't
    ///   be kept, or `CancellationError` when it was cancelled.
    func handle(_ answer: RiskQuestionAnswer) -> any AsynchronousUnitOfWork<Void>
}

// The entry is recorded as not kept before it is appended, as every screen does, so a catch-up to
// Health running meanwhile leaves it to this handler's own write (HealthSync). Saved rather than
// kept: keeping asks for Health access the first time, and a sheet can't show from the lock screen.
// That record also tells a second answer to the same question, which names the same entry, from
// the first while the first is still logging it; the log, read before the append, tells it once the
// first is kept, and an entry the person logged themselves too. Rejected: a queue of the handler's
// own for the read and the append, which the record already orders for the one case it would.
struct _RiskQuestionAnswerHandler: RiskQuestionAnswerHandler {
    private static let logger = Logger(subsystem: "MigraineRiskService", category: "RiskQuestionAnswerHandler")
    @ConstructorInjected(Container.migraineLogStore) private var migraineLog: MigraineLogStore
    @ConstructorInjected(Container.healthService) private var health: HealthService
    @ConstructorInjected(Container.unkeptMigraines) private var unkept: UnkeptMigraines
    @ConstructorInjected(Container.healthWriteQueue) private var healthQueue: SerialTaskQueue
    @ConstructorInjected(Container.migraineModelStore) private var modelStore: MigraineModelStore

    func handle(_ answer: RiskQuestionAnswer) -> any AsynchronousUnitOfWork<Void> {
        switch answer.answer {
        case .yes:
            let entry = MigraineEntry(id: answer.question.entryIdentifier, start: answer.entryStart, kind: answer.question.kind.kind)
            let migraineLog = migraineLog
            let health = health
            let unkept = unkept
            let healthQueue = healthQueue
            return DeferredTask {
                guard unkept.insert(entry) else {
                    Self.logger.info("A Yes already being logged was passed over")
                    return
                }
                do {
                    let nearby = DateInterval(
                        start: entry.start.addingTimeInterval(-RiskQuestionAnswer.duplicateWindow),
                        duration: 2 * RiskQuestionAnswer.duplicateWindow
                    )
                    let logged = try await migraineLog.entries(in: nearby).execute()
                    guard !logged.contains(where: { $0.kind.category == entry.kind.category }) else {
                        unkept.remove(entry)
                        Self.logger.info("A Yes the log already held an entry for was passed over")
                        return
                    }
                    try await migraineLog.append(entry).execute()
                } catch {
                    unkept.remove(entry)
                    throw error
                }
                Self.logger.info("A Yes logged an entry")
                HealthSync.save(entry, to: health, unkept: unkept, on: healthQueue)
            }
        case .no:
            return modelStore.keepNegativeAnswer(at: answer.askedHour, of: answer.question.kind)
        }
    }
}

extension RiskQuestionAnswer {
    // An hour, as the person may read the question some minutes after it arrives and is answering
    // about then; later than that, the answer says more about when they answered.
    /// How long after a question about now a Yes still starts the entry when it was asked: an hour.
    public static let liveStartWindow: TimeInterval = 60 * 60

    // Two hours: a person who logs with the one-tap button or the watch and then answers the question
    // has logged one episode, at most a few minutes to an hour or so from the time the question
    // names; two episodes of one kind starting within two hours of each other are rarer than that.
    /// How close to the start a Yes would give an entry of the same kind already logged must have
    /// started, either side, for the Yes to log nothing: two hours.
    public static let duplicateWindow: TimeInterval = 2 * 60 * 60

    /// When an entry a Yes logs starts: the question's time when answered within
    /// ``liveStartWindow`` of it (or before it, as when the clock was set back), the answer's time
    /// otherwise; the hour asked about for a question about the night.
    var entryStart: Date {
        switch question.moment {
        case .now(let askedAt):
            answeredAt.timeIntervalSince(askedAt) <= Self.liveStartWindow ? askedAt : answeredAt
        case .overnight(let hour):
            hour
        }
    }

    /// The hour a No says the person wasn't having one: the whole hour of the question's time, or
    /// the hour asked about for a question about the night.
    var askedHour: Date {
        switch question.moment {
        case .now(let askedAt): _MigraineRiskService.wholeHour(before: askedAt)
        case .overnight(let hour): hour
        }
    }
}

extension Container {
    // Unique: it holds nothing of its own; the stores and the queue it resolves hold the state.
    /// What the person's Yes or No to a risk question does, which the app's notification delegate
    /// calls.
    public static let riskQuestionAnswerHandler = Factory { _RiskQuestionAnswerHandler() as RiskQuestionAnswerHandler }
}
