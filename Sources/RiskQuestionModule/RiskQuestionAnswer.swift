import Foundation

// Codable so an answer given on the watch travels to the iPhone whole (WatchTransfer), and the iPhone
// acts on it as on one given there.
/// The person's answer to a ``RiskQuestion``, given with a notification's Yes or No.
public struct RiskQuestionAnswer: Hashable, Sendable, Codable {
    /// Yes or No.
    public enum Answer: Hashable, Sendable, Codable {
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

    // Worked out the same on the iPhone and the watch, so a Yes given on each to one question within
    // the hour names one entry at one start, which the iPhone keeps once.
    /// When an entry a Yes logs starts: the question's time when answered within
    /// ``liveStartWindow`` of it (or before it, as when the clock was set back), the answer's time
    /// otherwise; the hour asked about for a question about the night.
    package var entryStart: Date {
        switch question.moment {
        case .now(let askedAt):
            answeredAt.timeIntervalSince(askedAt) <= Self.liveStartWindow ? askedAt : answeredAt
        case .overnight(let hour):
            hour
        }
    }
}

/// A notification's response that answers no question: the notification itself tapped or
/// dismissed, or a notification that asked none.
public struct NotAnAnswer: Error, Hashable, Sendable {}
