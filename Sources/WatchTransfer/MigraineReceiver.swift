import Afluent
import DependencyInjection
import Foundation
import MigraineLog
import Mockable
import os

/// The iPhone's side of a migraine logged on the watch: each one that arrives is kept in the
/// iPhone's migraine log once, however often it arrives and even after the person deleted it, and a
/// receipt goes back to the watch once it is kept.
@Mockable
public protocol MigraineReceiver: Sendable {
    /// Keeps the migraine `userInfo` holds in the migraine log and sends the watch a
    /// ``MigraineReceipt`` for it.
    ///
    /// A migraine received before, kept or deleted since, isn't kept again, but gets its receipt
    /// again. User info that holds no migraine is dropped. A migraine the log couldn't keep gets no
    /// receipt, after the failure is logged, so the watch keeps it and sends it again.
    ///
    /// ``WatchInbox`` hands it each delivery that isn't a batch of readings, one at a time.
    ///
    /// - Parameter userInfo: User info the watch sent.
    func receive(_ userInfo: [String: Data]) async
}

// Each delivery is checked and kept before the next is handed over (WatchInbox), so two copies of a
// migraine that arrive together can't both find the log without it.
// Health gets a migraine from the watch as it gets every other: the home screen writes every
// migraine in the log to Health each time it loads, once the person has let it.
struct _MigraineReceiver: MigraineReceiver {
    private static let logger = Logger(subsystem: "WatchTransfer", category: "MigraineReceiver")
    // RemoteLogging never sends the category "OnDevice", at any level: this says the person logged
    // a migraine on the watch.
    private static let onDeviceLogger = Logger(subsystem: "WatchTransfer", category: "OnDevice")
    @ConstructorInjected(Container.watchSession) private var session: WatchSession
    @ConstructorInjected(Container.migraineLogStore) private var migraineLog: MigraineLogStore
    @ConstructorInjected(Container.receivedMigraineIDs) private var receivedIDs: ReceivedMigraineIDs

    func receive(_ userInfo: [String: Data]) async {
        await keep(userInfo)
    }

    // The receipt goes only once the log holds the migraine and its identifier is kept, the log
    // first: kept the other way round, a failed append would leave an identifier whose migraine
    // nothing holds, and its next arrival would get a receipt and be lost. One whose identifier
    // couldn't be kept gets no receipt, so it comes again and finds itself in the log.
    // The log looks entries up by when they started, and a copy carries the same start, so the
    // entries that started at that moment are all that need reading.
    /// Keeps the migraine `userInfo` holds, unless it was received before, then sends its receipt.
    private func keep(_ userInfo: [String: Data]) async {
        let entry: MigraineEntry
        do {
            entry = try MigraineEntry(userInfo: userInfo)
        } catch {
            // Nothing of what arrived is logged: it may hold part of a migraine.
            Self.logger.error("Dropped user info from the watch that holds no migraine")
            return
        }
        do {
            if try await receivedIDs.contains(entry.id).execute() {
                Self.onDeviceLogger.debug("MigraineReceiver: a migraine from the watch arrived again")
            } else {
                let kept = try await migraineLog.entries(in: DateInterval(start: entry.start, duration: 0)).execute()
                if !kept.contains(where: { $0.id == entry.id }) {
                    try await migraineLog.append(entry).execute()
                }
                try await receivedIDs.insert(entry.id).execute()
            }
            try await session.transferUserInfo(MigraineReceipt(id: entry.id).userInfo).execute()
        } catch {
            Self.log(error)
        }
    }

    /// Logs why keeping a migraine from the watch failed. The errors thrown here are payload-free,
    /// so they name the failure and carry nothing the person recorded.
    private static func log(_ error: any Error) {
        switch error {
        case is CancellationError:
            return
        case let error as MigraineLogError:
            logger.error("Keeping a migraine from the watch failed: \(String(describing: error), privacy: .public)")
        case let error as ReceivedMigraineIDsError:
            logger.error("Keeping a migraine from the watch failed: \(String(describing: error), privacy: .public)")
        case let error as WatchSessionError:
            logger.error("Sending a receipt to the watch failed: \(String(describing: error), privacy: .public)")
        default:
            // Nothing else is thrown, but an error of unknown shape could carry a value.
            logger.error("Keeping a migraine from the watch failed: \(String(describing: error), privacy: .private)")
        }
    }
}

extension Container {
    // Unique: the receiver holds nothing of its own; the log, the identifiers and the session it uses
    // are cached.
    /// The iPhone's side of a migraine logged on the watch.
    public static let migraineReceiver = Factory { _MigraineReceiver() as MigraineReceiver }
}
