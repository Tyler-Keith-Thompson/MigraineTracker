import Afluent
import Foundation

// A thin adapter over WCSession, which only iOS and watchOS have. The decisions (what a migraine's
// user info holds, when it is sent, what happens to one that arrives) live in MigraineSender and
// MigraineReceiver, the wait for activation in ActivationGate, and which deliveries were dealt with in
// DeliveryQueue, where the Mac tests reach them; this file only translates WatchConnectivity's calls and callbacks.
#if canImport(WatchConnectivity)
import os
import WatchConnectivity

// An NSObject because WCSessionDelegate is an Objective-C protocol. Sendable because every stored
// property is Sendable and never reassigned, and WCSession.default is read where it is used rather
// than kept.
final class _WatchSession: NSObject, WatchSession, WCSessionDelegate {
    private static let logger = Logger(subsystem: "WatchTransfer", category: "_WatchSession")

    let failedUserInfo: AsyncStream<[String: Data]>
    let receivedMessages: AsyncStream<WatchMessage>
    private let failed: AsyncStream<[String: Data]>.Continuation
    private let messages: AsyncStream<WatchMessage>.Continuation
    private let received = DeliveryQueue(keeping: .every)
    // The newest alone: a context replaces the one before it, so an older one waiting unread says
    // nothing the newer doesn't.
    private let context = DeliveryQueue(keeping: .newest)
    // Closed until an activation succeeds, and again while the session activates anew; a transfer
    // waits on it. A later successful activation reopens it after a failed one.
    private let activation = ActivationGate()
    // Whether the other device's app can be messaged now. It is often still false as the session
    // activates and turns true a moment later, so a message waits for it rather than fails.
    private let reachability = CurrentValueSubject(false)

    override init() {
        (failedUserInfo, failed) = AsyncStream.makeStream()
        (receivedMessages, messages) = AsyncStream.makeStream()
        super.init()
    }

    var receivedUserInfo: AsyncStream<[String: Data]> { received.deliveries }

    var receivedApplicationContext: AsyncStream<[String: Data]> { context.deliveries }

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

    func sentApplicationContext() -> any AsynchronousUnitOfWork<[String: Data]> {
        activation.passage()
            .map { _ in WCSession.default.applicationContext.compactMapValues { $0 as? Data } }
    }

    #if os(iOS)
    func remainingComplicationTransfers() -> any AsynchronousUnitOfWork<Int> {
        activation.passage()
            .map { _ in WCSession.default.remainingComplicationUserInfoTransfers }
    }

    func transferCurrentComplicationUserInfo(_ userInfo: [String: Data]) -> any AsynchronousUnitOfWork<Void> {
        activation.passage()
            .map { _ in
                _ = WCSession.default.transferCurrentComplicationUserInfo(userInfo)
            }
    }
    #else
    func remainingComplicationTransfers() -> any AsynchronousUnitOfWork<Int> {
        DeferredTask { throw WatchSessionError.unsupported }
    }

    func transferCurrentComplicationUserInfo(_ userInfo: [String: Data]) -> any AsynchronousUnitOfWork<Void> {
        DeferredTask { throw WatchSessionError.unsupported }
    }
    #endif

    // The answer comes through a subject rather than a continuation: cancelling the work, as a time
    // limit does, ends the wait for it, where a continuation would wait for WatchConnectivity's own
    // limit. It calls exactly one of the two handlers, perhaps after that, when the send is refused.
    func sendMessage(_ message: [String: Data]) -> any AsynchronousUnitOfWork<[String: Data]> {
        let activation = activation
        let reachability = reachability
        return DeferredTask {
            try await activation.passage().execute()
            for try await isReachable in reachability where isReachable { break }
            try Task.checkCancellation()
            let answer = SingleValueSubject<[String: Data]>()
            WCSession.default.sendMessage(message) { reply in
                try? answer.send(reply.compactMapValues { $0 as? Data })
            } errorHandler: { error in
                try? answer.send(error: WatchSessionError(messageFailure: error))
            }
            return try await answer.execute()
        }
    }

    // Key-value observing, as WatchConnectivity tells its delegate nothing of it. The observation
    // ends with the task that holds it.
    func contentPending() -> AsyncStream<Bool> {
        let activation = activation
        return AsyncStream { continuation in
            let observing = Task {
                do {
                    try await activation.passage().execute()
                } catch {
                    continuation.finish()
                    return
                }
                let observation = WCSession.default.observe(\.hasContentPending, options: [.initial, .new]) { session, _ in
                    continuation.yield(session.hasContentPending)
                }
                // Never sent: the wait ends with the task's cancellation.
                try? await SingleValueSubject<Void>().execute()
                observation.invalidate()
            }
            continuation.onTermination = { _ in observing.cancel() }
        }
    }

    func deliveriesHandled() -> any AsynchronousUnitOfWork<Void> {
        let context = context
        let received = received
        return DeferredTask {
            try await context.handled().execute()
            try await received.handled().execute()
        }
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: (any Error)?) {
        if activationState == .activated {
            // The context the other device sent while this app wasn't running waits here, and
            // arrives through no callback.
            let waiting = session.receivedApplicationContext.compactMapValues { $0 as? Data }
            if !waiting.isEmpty {
                context.deliver(waiting)
            }
            reachability.send(session.isReachable)
            activation.set(.activated)
        } else {
            // The error names a WatchConnectivity failure and carries nothing the person recorded.
            Self.logger.error("The watch session didn't activate: \(String(describing: error), privacy: .public)")
            activation.set(.failed(.notActivated))
        }
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        received.deliver(userInfo.compactMapValues { $0 as? Data })
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        context.deliver(applicationContext.compactMapValues { $0 as? Data })
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        reachability.send(session.isReachable)
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        // Safe to call from any thread, as WatchConnectivity's documentation says of its handlers; the
        // message calls it once.
        nonisolated(unsafe) let replyHandler = replyHandler
        messages.yield(WatchMessage(contents: message.compactMapValues { $0 as? Data }) { replyHandler($0) })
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
    let receivedMessages = AsyncStream<WatchMessage> { $0.finish() }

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

    func sentApplicationContext() -> any AsynchronousUnitOfWork<[String: Data]> {
        DeferredTask { throw WatchSessionError.unsupported }
    }

    func remainingComplicationTransfers() -> any AsynchronousUnitOfWork<Int> {
        DeferredTask { throw WatchSessionError.unsupported }
    }

    func transferCurrentComplicationUserInfo(_ userInfo: [String: Data]) -> any AsynchronousUnitOfWork<Void> {
        DeferredTask { throw WatchSessionError.unsupported }
    }

    func sendMessage(_ message: [String: Data]) -> any AsynchronousUnitOfWork<[String: Data]> {
        DeferredTask { throw WatchSessionError.unsupported }
    }

    func contentPending() -> AsyncStream<Bool> {
        AsyncStream { $0.finish() }
    }

    func deliveriesHandled() -> any AsynchronousUnitOfWork<Void> {
        DeferredTask {}
    }
}
#endif
