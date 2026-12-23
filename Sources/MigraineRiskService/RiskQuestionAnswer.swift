import Foundation

/// The person's answer to a ``RiskQuestion``, given with a notification's Yes or No.
public struct RiskQuestionAnswer: Hashable, Sendable {
    /// Yes or No.
    public enum Answer: Hashable, Sendable {
        /// The pain is here, or came.
        case yes
        /// It isn't, or didn't.
        case no
    }

    /// The question answered.
    public let question: RiskQuestion
    /// The answer.
    public let answer: Answer
    /// When the person answered.
    public let answeredAt: Date

    /// The answer `answer` to `question`, given at `answeredAt`.
    ///
    /// - Parameters:
    ///   - question: The question answered.
    ///   - answer: The answer.
    ///   - answeredAt: When the person answered.
    public init(question: RiskQuestion, answer: Answer, answeredAt: Date) {
        self.question = question
        self.answer = answer
        self.answeredAt = answeredAt
    }

    // Only the two actions answer: tapping the notification itself opens the app and dismissing it
    // says nothing, so neither counts as a No (no answer is neither).
    /// The answer a notification's response holds: the action the person picked and the question the
    /// notification carried.
    ///
    /// - Parameters:
    ///   - actionIdentifier: The identifier of the action picked, as `UNNotificationResponse` gives it.
    ///   - userInfo: The notification's user info.
    ///   - answeredAt: When the person answered.
    /// - Throws: ``NotAnAnswer`` when the action is neither Yes nor No, or the notification carries no
    ///   question this version reads.
    public init(actionIdentifier: String, userInfo: [AnyHashable: Any], answeredAt: Date) throws(NotAnAnswer) {
        let answer: Answer
        switch actionIdentifier {
        case RiskQuestionCategory.yesIdentifier: answer = .yes
        case RiskQuestionCategory.noIdentifier: answer = .no
        default: throw NotAnAnswer()
        }
        self.init(question: try RiskQuestion(userInfo: userInfo), answer: answer, answeredAt: answeredAt)
    }
}

/// A notification's response that answers no question: the notification itself tapped or
/// dismissed, or a notification that asked none.
public struct NotAnAnswer: Error, Hashable, Sendable {}
