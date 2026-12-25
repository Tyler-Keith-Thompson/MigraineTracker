import Afluent
import Foundation
import Mockable

// A seam of its own, apart from the risk service: the app's notification delegate calls it when the
// person taps Yes or No, maybe with the app in the background or the device locked, and a test of the
// delegate's wiring replaces it. Declared here, beside the question, and made in MigraineRiskService
// (Container.riskQuestionAnswerHandler), so the iPhone's reader of what the watch sends hands a No
// given on the wrist to it without importing the risk service.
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
    /// When a Yes fails, a notification tells the person it wasn't saved and how to log it, as they
    /// answered without opening the app; a cancelled one shows none.
    /// A migraine or headache goes to Health once the log has it, unless the person was never asked
    /// for access there, when the next copy the app makes in front takes it.
    ///
    /// - Parameter answer: The person's answer.
    /// - Returns: Work that acts on it, and throws a ``/MigraineLog/MigraineLogError`` when the entry
    ///   couldn't be logged, the risk service's `MigraineModelStoreError` or the data key's errors when
    ///   the No couldn't be kept, or `CancellationError` when it was cancelled.
    func handle(_ answer: RiskQuestionAnswer) -> any AsynchronousUnitOfWork<Void>
}
