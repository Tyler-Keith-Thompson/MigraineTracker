import Afluent
import DependencyInjection
import Foundation
import MigraineLog
import Mockable
import RiskQuestionModule

/// The watch's side of a question about the risk, forwarded from the iPhone and answered on the
/// wrist: a Yes is kept and sent as a migraine is, and a No is sent for the iPhone to keep.
@Mockable
public protocol RiskQuestionAnswerSender: Sendable {
    /// Sends `answer` on to the iPhone, as work that runs when it is executed.
    ///
    /// A Yes keeps an entry of the question's kind in the watch's log through ``MigraineSender``, named
    /// by the question and starting when the iPhone's Yes to it would, and sends it, so the iPhone
    /// keeps it once even when the person answers there too. A No goes to the iPhone as the answer,
    /// which ``WatchInbox`` hands to the iPhone's answer handler, as a No given there is.
    ///
    /// - Parameter answer: The person's answer, given on the watch.
    /// - Returns: Work that sends it, and throws a ``/MigraineLog/MigraineLogError`` when the watch's
    ///   log couldn't keep a Yes; for a No, ``WatchSessionError/unsupported`` when the device can't
    ///   connect to another or ``WatchSessionError/notActivated`` when the session's last activation
    ///   failed; or `CancellationError` when it was cancelled.
    func send(_ answer: RiskQuestionAnswer) -> any AsynchronousUnitOfWork<Void>
}

// A Yes through the sender's log rather than as an answer: the log keeps it across launches until
// the iPhone's receipt arrives, where a transfer that keeps failing is dropped at the end of its
// launch. A No has nothing to keep on the watch, so it goes as the answer, and a failed transfer of
// it is sent again by the migraine sender's run, which sends again whatever transfer failed.
// Rejected: a Yes sent as an answer for the iPhone's handler to log (lost with a failed transfer),
// and a No kept in a log of its own on the watch (a store for a rare answer whose loss costs one
// hour of training).
struct _RiskQuestionAnswerSender: RiskQuestionAnswerSender {
    @ConstructorInjected(Container.migraineSender) private var migraines: MigraineSender
    @ConstructorInjected(Container.watchSession) private var session: WatchSession

    func send(_ answer: RiskQuestionAnswer) -> any AsynchronousUnitOfWork<Void> {
        switch answer.answer {
        case .yes:
            return migraines.keep(MigraineEntry(
                id: answer.question.entryIdentifier,
                start: answer.entryStart,
                kind: answer.question.kind.kind
            ))
        case .no:
            let session = session
            return DeferredTask { try await session.transferUserInfo(try answer.userInfo()).execute() }
        }
    }
}

extension Container {
    // Unique: the sender holds nothing of its own; the migraine sender and the session it uses hold
    // the state.
    /// The watch's side of a question about the risk answered on the wrist.
    public static let riskQuestionAnswerSender = Factory { _RiskQuestionAnswerSender() as RiskQuestionAnswerSender }
}
