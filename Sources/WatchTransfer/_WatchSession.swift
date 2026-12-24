import Afluent
import Foundation

// A thin adapter over WCSession, which only iOS and watchOS have. The decisions (what a migraine's
// user info holds, when it is sent, what happens to one that arrives) live in MigraineSender and
// MigraineReceiver, and the wait for activation in ActivationGate, where the Mac tests reach them;
// this file only translates WatchConnectivity's calls and callbacks.
#if canImport(WatchConnectivity)
import os
import WatchConnectivity

// An NSObject because WCSessionDelegate is an Objective-C protocol. Sendable because every stored
// property is Sendable and never reassigned, and WCSession.default is read where it is used rather
// than kept.
final class _WatchSession: NSObject, WatchSession, WCSessionDelegate {
    private static let logger = Logger(subsystem: "WatchTransfer", category: "_WatchSession")

    let receivedUserInfo: AsyncStream<[String: Data]>
    let failedUserInfo: AsyncStream<[String: Data]>
    let receivedApplicationContext: AsyncStream<[String: Data]>
    private let received: AsyncStream<[String: Data]>.Continuation
    private let failed: AsyncStream<[String: Data]>.Continuation
    private let context: AsyncStream<[String: Data]>.Continuation
    // Closed until an activation succeeds, and again while the session activates anew; a transfer
    // waits on it. A later successful activation reopens it after a failed one.
    private let activation = ActivationGate()

    override init() {
        (receivedUserInfo, received) = AsyncStream.makeStream()
        (failedUserInfo, failed) = AsyncStream.makeStream()
        // The newest alone: a context replaces the one before it, so an older one waiting unread
        // says nothing the newer doesn't.
        (receivedApplicationContext, context) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
        super.init()
    }

    func activate() {
        guard WCSession.isSupported() else {
            activation.set(.failed(.unsupported))
            return
        }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func transferUserInfo(_ userInfo: [String: Data]) -> any AsynchronousUnitOfWork<Void> {
        activation.passage()
            .map { _ in
                _ = WCSession.default.transferUserInfo(userInfo)
            }
    }

    func outstandingUserInfo() -> any AsynchronousUnitOfWork<[[String: Data]]> {
        activation.passage()
            .map { _ in
                WCSession.default.outstandingUserInfoTransfers.map { $0.userInfo.compactMapValues { $0 as? Data } }
            }
    }

    func updateApplicationContext(_ context: [String: Data]) -> any AsynchronousUnitOfWork<Void> {
        activation.passage()
            .tryMap { _ in
                do {
                    try WCSession.default.updateApplicationContext(context)
                } catch {
                    let refusal = WatchSessionError(contextRefusal: error)
                    // The code says why, and carries none of the context. No watch to read it is an
                    // ordinary state, so it stays below the level remote logging sends.
                    if refusal == .counterpartUnavailable {
                        Self.logger.debug("No watch app to update the context of: \((error as NSError).code, privacy: .public)")
                    } else {
                        Self.logger.notice("The context wasn't updated: \((error as NSError).code, privacy: .public)")
                    }
                    throw refusal
                }
            }
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: (any Error)?) {
        if activationState == .activated {
            // The context the other device sent while this app wasn't running waits here, and
            // arrives through no callback.
            let waiting = session.receivedApplicationContext.compactMapValues { $0 as? Data }
            if !waiting.isEmpty {
                context.yield(waiting)
            }
            activation.set(.activated)
        } else {
            // The error names a WatchConnectivity failure and carries nothing the person recorded.
            Self.logger.error("The watch session didn't activate: \(String(describing: error), privacy: .public)")
            activation.set(.failed(.notActivated))
        }
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        received.yield(userInfo.compactMapValues { $0 as? Data })
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        context.yield(applicationContext.compactMapValues { $0 as? Data })
    }

    // Finished without an error means only that the other device's delegate was handed the user
    // info, not that its app kept it, so it says nothing here; that comes back as a receipt. Finished
    // with an error is final: WatchConnectivity doesn't try that transfer again.
    func session(_ session: WCSession, didFinish userInfoTransfer: WCSessionUserInfoTransfer, error: (any Error)?) {
        guard let error else { return }
        // The code says why, and carries no user info.
        Self.logger.notice("A transfer failed: \((error as NSError).code, privacy: .public)")
        failed.yield(userInfoTransfer.userInfo.compactMapValues { $0 as? Data })
    }

    #if os(iOS)
    func sessionDidBecomeInactive(_ session: WCSession) {}

    // The person switched to another watch: activating again connects to it. Transfers wait for that
    // activation, as they did for the first.
    func sessionDidDeactivate(_ session: WCSession) {
        activation.set(.activating)
        session.activate()
    }
    #endif
}
#else
// Where WatchConnectivity doesn't exist (macOS, Linux): no other device, so nothing arrives and
// nothing can be sent.
struct _WatchSession: WatchSession {
    let receivedUserInfo = AsyncStream<[String: Data]> { $0.finish() }
    let failedUserInfo = AsyncStream<[String: Data]> { $0.finish() }
    let receivedApplicationContext = AsyncStream<[String: Data]> { $0.finish() }

    func activate() {}

    func updateApplicationContext(_ context: [String: Data]) -> any AsynchronousUnitOfWork<Void> {
        DeferredTask { throw WatchSessionError.unsupported }
    }

    func transferUserInfo(_ userInfo: [String: Data]) -> any AsynchronousUnitOfWork<Void> {
        DeferredTask { throw WatchSessionError.unsupported }
    }

    func outstandingUserInfo() -> any AsynchronousUnitOfWork<[[String: Data]]> {
        DeferredTask { throw WatchSessionError.unsupported }
    }
}
#endif
