import Afluent
import Clocks
import DependencyInjection
import Foundation
import MigraineLog
import Mockable
import os
import RiskQuestionModule

/// The watch's side of logging a migraine: each one is kept in the watch's own sealed log, offered
/// for Undo, and sent to the iPhone once Undo's time runs out; the watch's copy is removed once the
/// iPhone's ``MigraineReceipt`` says it kept it.
///
/// The watch's log is where a migraine waits until the iPhone confirms it, so one the app closed on
/// before it was sent, one whose transfer failed, and one the iPhone couldn't keep all go again the
/// next time the app launches.
@Mockable
public protocol MigraineSender: Sendable {
    /// The state a tap of the log button in `state` leads to: a new entry of `kind`, starting now,
    /// being saved. An entry Undo was still offered for, or whose time just ran out, is sent to the
    /// iPhone as the new one takes its place. While an entry is being saved or removed, the tap does
    /// nothing.
    ///
    /// - Parameters:
    ///   - state: The state the screen shows when the button is tapped.
    ///   - kind: The kind of pain the button logs.
    /// - Returns: The state the screen shows next.
    func log(after state: WatchLogState, kind: PainKind) -> WatchLogState

    /// The work `state` starts, ending in the state the screen shows after it, or nil when it ends in
    /// none: saving keeps the entry in the watch's log, a logged entry waits out Undo's time, a kept
    /// one is sent, and a removal takes it out of the watch's log.
    ///
    /// The screen can start the work of one state more than once, as when a sheet covers it and goes
    /// away. Undo's time runs from when the entry was logged however often its wait starts, and ends at
    /// once when it has passed; a kept entry is sent once, and again only when sending it failed.
    ///
    /// Saves and removals run to the end even when the caller is cancelled, and then give back their
    /// state; Undo's wait ends with nil when the caller is cancelled, as the screen cancels it when
    /// Undo is tapped.
    ///
    /// - Parameter state: The state the screen shows.
    /// - Returns: The state its work ended in, or nil when the screen stays as it is.
    func next(after state: WatchLogState) async -> WatchLogState?

    /// Keeps `entry` in the watch's log and sends it to the iPhone at once, with no Undo, as work
    /// that runs when it is executed: for a migraine the person logged by answering a question
    /// rather than with the button, which has Undo of its own.
    ///
    /// An entry the watch's log already holds, as when the same answer arrives twice, isn't kept
    /// again, but is sent again; the iPhone keeps it once. A send that fails leaves it in the watch's
    /// log, which the next launch sends, as it does a migraine logged with the button. One the session
    /// doesn't take within two seconds goes on after the work ends, so whoever waits hears of the save.
    ///
    /// - Parameter entry: The migraine to keep and send.
    /// - Returns: Work that keeps and sends it, and throws a ``/MigraineLog/MigraineLogError`` when the
    ///   watch's log couldn't keep it, when nothing is sent, or `CancellationError` when it
    ///   was cancelled before it was kept.
    func keep(_ entry: MigraineEntry) -> any AsynchronousUnitOfWork<Void>

    /// Activates the watch session, sends every migraine in the watch's log that started before now
    /// and isn't on its way already, then removes each one from the watch's log as the iPhone's
    /// receipt for it arrives, until the session's deliveries end. A ``PressureReport`` the iPhone
    /// sent for the watch face arrives the same way, and goes to ``PressureReportReceiver``.
    ///
    /// A transfer that fails is sent again 30 seconds later, then after a wait that doubles each time
    /// it fails again, up to five times a launch; after that it waits in the watch's log for the next
    /// launch.
    ///
    /// Call it once, as the app launches; it returns only when the session's deliveries end.
    func run() async
}

struct _MigraineSender: MigraineSender {
    private static let logger = Logger(subsystem: "WatchTransfer", category: "MigraineSender")
    // RemoteLogging never sends the category "OnDevice", at any level: this says the person logged
    // a migraine. The watch sends no log today; the category keeps it so if it ever does.
    private static let onDeviceLogger = Logger(subsystem: "WatchTransfer", category: "OnDevice")
    @ConstructorInjected(Container.migraineLogStore) private var migraineLog: MigraineLogStore
    @ConstructorInjected(Container.watchSession) private var session: WatchSession
    @ConstructorInjected(Container.pressureReportReceiver) private var reports: PressureReportReceiver
    @ConstructorInjected(Container.migraineLogClock) private var wallClock: WallClock
    @ConstructorInjected(Container.watchTransferClock) private var clock: AnyClock<Duration>
    /// The entry the screen logged last: when its Undo runs out, on `clock`, and whether it was sent.
    private let lastLogged = LastLogged()

    /// How many times a launch sends a failed transfer again.
    private static let resendLimit: UInt = 5

    /// How long ``keep(_:)`` waits for the session to take the entry.
    private static let sendLimit = Duration.seconds(2)

    func log(after state: WatchLogState, kind: PainKind) -> WatchLogState {
        guard !state.isBusy else { return state }
        if let previous = state.sentByNextTap {
            let sender = self
            Task { await sender.sendOnce(previous) }
        }
        return .saving(MigraineEntry(start: wallClock.now, kind: kind))
    }

    func next(after state: WatchLogState) async -> WatchLogState? {
        switch state {
        case .saving(let entry):
            return await save(entry)
        case .logged(let entry):
            // Until a moment rather than for a while: a sheet over the screen cancels this wait, and it
            // starts again as the sheet goes away.
            do {
                try await clock.sleep(until: lastLogged.undoDeadline(for: entry, startingWith: newUndoDeadline))
            } catch {
                // Cancelled: Undo was tapped, the button logged another, or the screen went away.
                return nil
            }
            return Task.isCancelled ? nil : .kept(entry)
        case .kept(let entry):
            await sendOnce(entry)
            return nil
        case .removing(let entry):
            return await remove(entry)
        case .ready, .removed, .notRemoved, .failed:
            return nil
        }
    }

    // The log keeps an entry once, so one it holds already needs no look here first. The send runs in
    // a task of its own, so it ends even when the caller stops waiting. It waits for the session to
    // activate, which can take long, and for ever with no iPhone paired; waited for at all, as the system
    // may suspend an app it started in the background for this once the work ends.
    func keep(_ entry: MigraineEntry) -> any AsynchronousUnitOfWork<Void> {
        let migraineLog = migraineLog
        let sender = self
        return DeferredTask {
            try await migraineLog.append(entry).execute()
            let sent = SingleValueSubject<Void>()
            Task {
                await sender.send(entry)
                try? sent.send()
            }
            try? await sent.timeout(Self.sendLimit, clock: sender.clock).execute()
        }
    }

    // The cutoff is read before anything is awaited, so a migraine logged after the app launched,
    // whose Undo may still show, isn't sent early; one already sent and sent again is kept once
    // (MigraineReceiver). The session's deliveries can have only one reader, so the reports that come
    // among the receipts are handed on from here.
    func run() async {
        let cutoff = wallClock.now
        session.activate()
        await withDiscardingTaskGroup { group in
            group.addTask { await resendFailed() }
            await sendUnsent(startedBefore: cutoff)
            for await userInfo in session.receivedUserInfo {
                if PressureReport.isReport(userInfo) {
                    reports.receive(userInfo)
                } else {
                    await removeReceived(userInfo)
                }
            }
        }
    }

    // On the clock rather than the wall clock and the entry's start: setting the watch's time would
    // cut Undo short or draw it out.
    /// When Undo's time runs out for an entry logged now.
    private var newUndoDeadline: AnyClock<Duration>.Instant {
        clock.now.advanced(by: WatchLogState.undoTime)
    }

    // In a task of its own: leaving the screen must not cancel a save the person tapped for.
    // Awaiting a task's value doesn't cancel it.
    /// Keeps `entry` in the watch's log, ending in the state the screen shows after it.
    private func save(_ entry: MigraineEntry) async -> WatchLogState {
        let migraineLog = migraineLog
        let sender = self
        return await Task {
            do {
                try await migraineLog.append(entry).execute()
                sender.lastLogged.undoDeadline(for: entry, startingWith: sender.newUndoDeadline)
                return .logged(entry)
            } catch {
                Self.log(error, doing: "Logging a migraine")
                return .failed(entry)
            }
        }.value
    }

    // In a task of its own for the reason `save` gives. An entry the log no longer holds is what
    // Undo asked for, so it counts as removed.
    /// Removes `entry` from the watch's log, ending in the state the screen shows after it.
    private func remove(_ entry: MigraineEntry) async -> WatchLogState {
        let migraineLog = migraineLog
        return await Task {
            do {
                try await migraineLog.remove(entry).execute()
                return .removed(entry)
            } catch MigraineLogError.entryNotFound {
                Self.logger.notice("The migraine to undo was no longer in the watch's log")
                return .removed(entry)
            } catch {
                Self.log(error, doing: "Removing a migraine")
                return .notRemoved(entry)
            }
        }.value
    }

    // For what the screen asks alone. An answer to a question that arrives twice goes twice (`keep`),
    // and a launch sends whatever the watch's log still holds.
    /// Queues `entry` for the iPhone unless the screen's work queued it already.
    private func sendOnce(_ entry: MigraineEntry) async {
        guard lastLogged.claimSend(of: entry) else { return }
        if await !send(entry) { lastLogged.sendFailed(entry) }
    }

    // In a task of its own for the reason `save` gives. A failure leaves the entry in the watch's
    // log, so the next launch sends it.
    /// Queues `entry` for the iPhone.
    ///
    /// - Returns: Whether it was queued.
    @discardableResult
    private func send(_ entry: MigraineEntry) async -> Bool {
        let session = session
        return await Task {
            do {
                try await session.transferUserInfo(entry.userInfo).execute()
                return true
            } catch {
                Self.log(error, doing: "Sending a migraine to the iPhone")
                return false
            }
        }.value
    }

    // A transfer an earlier launch queued is still WatchConnectivity's until it arrives or fails,
    // so it isn't queued again. When they can't be read, every one goes: a copy is kept once.
    /// Sends every migraine in the watch's log that started before `cutoff` and isn't on its way
    /// already, earliest first.
    private func sendUnsent(startedBefore cutoff: Date) async {
        do {
            let outstanding = await outstandingIDs()
            let unsent = try await migraineLog.entries(in: DateInterval(start: .distantPast, end: cutoff)).execute()
            for entry in unsent where entry.start < cutoff && !outstanding.contains(entry.id) {
                await send(entry)
            }
        } catch {
            Self.log(error, doing: "Reading the migraines to send")
        }
    }

    /// The identifiers of the migraines whose transfers are still on their way, or none when they
    /// can't be read.
    private func outstandingIDs() async -> Set<UUID> {
        do {
            let outstanding = try await session.outstandingUserInfo().execute()
            return Set(outstanding.compactMap { try? MigraineEntry(userInfo: $0).id })
        } catch {
            Self.log(error, doing: "Reading the transfers on their way")
            return []
        }
    }

    // Each failure waits in a task of its own, so a long wait doesn't hold up another's. The tries
    // are counted by the user info, for this launch alone: the next one starts over, and sends
    // whatever is still in the watch's log.
    /// Sends each transfer that failed again, after a wait that grows with each failure of the same
    /// user info, until ``resendLimit`` tries.
    private func resendFailed() async {
        // A transfer fails when the session can't reach the iPhone's for a while, so the first wait
        // is long enough for that to pass, and the waits double from there: 30 seconds, then 1, 2, 4
        // and 8 minutes. Five tries never reach a cap, so the schedule has none.
        let backoff: ExponentialBackoffSchedule
        do {
            backoff = try ExponentialBackoffSchedule(initialDelay: .seconds(30), multiplier: 2)
        } catch {
            // Never taken: the initializer checks only that the delay isn't negative and the
            // multiplier is at least 1, which these literals are.
            Self.logger.error("The resend schedule was refused: \(String(describing: error), privacy: .public)")
            return
        }
        var tries: [[String: Data]: UInt] = [:]
        await withDiscardingTaskGroup { group in
            for await userInfo in session.failedUserInfo {
                let retry = tries[userInfo, default: 0]
                guard retry < Self.resendLimit else {
                    Self.logGivingUp(on: userInfo)
                    continue
                }
                tries[userInfo] = retry + 1
                let delay = backoff.delay(forRetry: retry)
                group.addTask { await resend(userInfo, after: delay) }
            }
        }
    }

    /// Queues `userInfo` again once `delay` has passed.
    private func resend(_ userInfo: [String: Data], after delay: Duration) async {
        do {
            try await clock.sleep(for: delay)
            try await session.transferUserInfo(userInfo).execute()
        } catch {
            Self.log(error, doing: "Sending \(userInfo.transferContents) to the iPhone again")
        }
    }

    // The watch's log holds only the migraines the iPhone hasn't confirmed, a handful at most, so
    // reading it whole to find the one a receipt names costs little, and the receipt needn't carry
    // the start the log files it by.
    /// Removes the migraine the receipt in `userInfo` names from the watch's log.
    private func removeReceived(_ userInfo: [String: Data]) async {
        do {
            let receipt = try MigraineReceipt(userInfo: userInfo)
            let waiting = try await migraineLog.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            guard let entry = waiting.first(where: { $0.id == receipt.id }) else {
                // A receipt for a copy sent twice, or for one the last launch removed.
                Self.onDeviceLogger.debug("MigraineSender: a migraine the iPhone kept was no longer in the watch's log")
                return
            }
            try await migraineLog.remove(entry).execute()
        } catch {
            Self.log(error, doing: "Removing a migraine the iPhone kept")
        }
    }

    // The failed transfers are the watch's every kind, migraines, answers to a question, the
    // recorder's batches of readings and the hours of movement alike, so the words say which, and what becomes of it.
    /// Logs that the transfer of `userInfo` is sent no more this launch.
    private static func logGivingUp(on userInfo: [String: Data]) {
        if PressureReadingBatch.isBatch(userInfo) {
            logger.notice("A transfer of barometer readings kept failing; the readings are dropped")
        } else if MovementHourBatch.isBatch(userInfo) {
            logger.notice("A transfer of the watch's records kept failing; the records are dropped")
        } else if RiskQuestionAnswer.isAnswer(userInfo) {
            logger.notice("A transfer of an answer to a question kept failing; the answer is dropped")
        } else {
            logger.notice("A migraine's transfer kept failing; it waits for the next launch")
        }
    }

    /// Logs why `what` failed. The errors thrown here are payload-free, so they name the failure and
    /// carry nothing the person recorded.
    private static func log(_ error: any Error, doing what: String) {
        switch error {
        case is CancellationError:
            return
        case let error as MigraineLogError:
            logger.error("\(what, privacy: .public) failed: \(String(describing: error), privacy: .public)")
        case let error as WatchSessionError:
            logger.error("\(what, privacy: .public) failed: \(String(describing: error), privacy: .public)")
        case let error as MalformedUserInfo:
            logger.error("\(what, privacy: .public) failed: \(String(describing: error), privacy: .public)")
        default:
            // Nothing else is thrown, but an error of unknown shape could carry a value.
            logger.error("\(what, privacy: .public) failed: \(String(describing: error), privacy: .private)")
        }
    }
}

extension [String: Data] {
    /// What a transfer of this user info carries, as the logs name it.
    fileprivate var transferContents: String {
        if PressureReadingBatch.isBatch(self) {
            "barometer readings"
        } else if MovementHourBatch.isBatch(self) {
            "the watch's records"
        } else if RiskQuestionAnswer.isAnswer(self) {
            "an answer to a question"
        } else {
            "a migraine"
        }
    }
}

extension WatchLogState {
    // The migraine Undo was offered for is kept once another takes its place. One just kept is sent
    // too: its own send starts only when SwiftUI next updates, which a tap may come before. Whichever
    // comes first sends it (LastLogged).
    /// The migraine a tap of the log button in this state sends to the iPhone, or nil when it sends
    /// none.
    fileprivate var sentByNextTap: MigraineEntry? {
        switch self {
        case .logged(let entry):
            return entry
        case .kept(let entry):
            return entry
        case .ready, .saving, .removing, .removed, .notRemoved, .failed:
            return nil
        }
    }
}

extension Container {
    // Cached: SwiftUI makes the screen again as it likes, and each must find when Undo's time for the
    // entry on it runs out and whether it was sent. One sender also keeps to one clock, as an AnyClock
    // counts its moments from when it was made, so one's deadline means nothing to another.
    /// The watch's side of logging a migraine.
    public static let migraineSender = Factory(scope: .cached) { _MigraineSender() as MigraineSender }
}
