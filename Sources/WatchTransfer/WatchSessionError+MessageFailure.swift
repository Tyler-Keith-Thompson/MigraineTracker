import Foundation

// WatchConnectivity's code is written out rather than read from WCError, for the reason
// WatchSessionError+ContextRefusal.swift gives; WatchSessionErrorMessageFailureTests checks it against
// WCError where it exists.
extension WatchSessionError {
    /// `WCError.Code.notReachable`.
    static let notReachableCode = 7007

    /// Sorts why a message got no answer: ``unreachable`` when the other device was out of reach,
    /// which is an ordinary state rather than a failure, and ``messageNotAnswered`` for anything
    /// else.
    ///
    /// - Parameter error: What `sendMessage(_:replyHandler:errorHandler:)` handed its error handler.
    package init(messageFailure error: any Error) {
        let error = error as NSError
        if error.domain == Self.watchConnectivityDomain, error.code == Self.notReachableCode {
            self = .unreachable
        } else {
            self = .messageNotAnswered
        }
    }
}
