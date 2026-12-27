import Afluent
import DependencyInjection
import Foundation
import HealthService
import LocalNotificationsModule
import MigraineLog
import MigraineLogging
import os
import RiskQuestionModule

// The entry is recorded as not kept before it is appended, as every screen does, so a catch-up to
// Health running meanwhile leaves it to this handler's own write (HealthSync). Saved rather than
// kept: keeping asks for Health access the first time, and a sheet can't show from the lock screen.
// That record also tells a second answer to the same question, which names the same entry, from
// the first while the first is still logging it; the log, read before the append, tells it once the
// first is kept, and an entry the person logged themselves too. Rejected: a queue of the handler's
// own for the read and the append, which the record already orders for the one case it would.
// A Yes that fails is told of by a notification, as it is answered without opening the app, so no
// screen could say it. A No that fails isn't: the person has nothing to log again.
struct _RiskQuestionAnswerHandler: RiskQuestionAnswerHandler {
    private static let logger = Logger(subsystem: "MigraineRiskService", category: "RiskQuestionAnswerHandler")
    // RemoteLogging never sends the category "OnDevice", at any level: these say how the person
    // answered.
    private static let onDeviceLogger = Logger(subsystem: "MigraineRiskService", category: "OnDevice")
    @ConstructorInjected(Container.migraineLogStore) private var migraineLog: MigraineLogStore
    @ConstructorInjected(Container.healthService) private var health: HealthService
    @ConstructorInjected(Container.unkeptMigraines) private var unkept: UnkeptMigraines
    @ConstructorInjected(Container.pendingHealthRemovals) private var removals: PendingHealthRemovals
    @ConstructorInjected(Container.healthWriteQueue) private var healthQueue: SerialTaskQueue
    @ConstructorInjected(Container.migraineModelStore) private var modelStore: MigraineModelStore
    @ConstructorInjected(Container.localNotifications) private var notifications: LocalNotifications

    func handle(_ answer: RiskQuestionAnswer) -> any AsynchronousUnitOfWork<Void> {
        switch answer.answer {
        case .yes:
            let entry = MigraineEntry(id: answer.question.entryIdentifier, start: answer.entryStart, kind: answer.question.kind.kind)
            let migraineLog = migraineLog
            let health = health
            let unkept = unkept
            let removals = removals
            let healthQueue = healthQueue
            let notifications = notifications
            return DeferredTask {
                guard unkept.insert(entry) else {
                    Self.onDeviceLogger.info("RiskQuestionAnswerHandler: a Yes already being logged was passed over")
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
                        Self.onDeviceLogger.info("RiskQuestionAnswerHandler: a Yes the log already held an entry for was passed over")
                        return
                    }
                    try await migraineLog.append(entry).execute()
                } catch {
                    unkept.remove(entry)
                    if !(error is CancellationError) {
                        await Self.tellUnsaved(answer.question, through: notifications)
                    }
                    throw error
                }
                Self.onDeviceLogger.info("RiskQuestionAnswerHandler: a Yes logged an entry")
                HealthSync.save(entry, to: health, records: HealthSyncRecords(unkept: unkept, removals: removals), on: healthQueue)
            }
        case .no:
            return modelStore.keepNegativeAnswer(at: answer.askedHour, of: answer.question.kind)
        }
    }

    // Throws nothing, so the handler's caller hears why the Yes failed, not why this did.
    /// Shows the person that their Yes to `question` wasn't saved, or logs that it couldn't be shown.
    private static func tellUnsaved(_ question: RiskQuestion, through notifications: LocalNotifications) async {
        do {
            try await notifications.post(.unsavedYes(to: question, answeredOn: .iPhone)).execute()
        } catch is CancellationError {
            return
        } catch {
            // LocalNotificationsError alone, payload-free.
            onDeviceLogger.error(
                "RiskQuestionAnswerHandler: that a Yes wasn't saved couldn't be shown: \(String(describing: error), privacy: .public)"
            )
        }
    }
}

extension RiskQuestionAnswer {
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
