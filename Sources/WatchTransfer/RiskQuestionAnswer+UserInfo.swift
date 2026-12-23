import Foundation
import RiskQuestionModule

// The whole answer as one value of JSON under its own key, apart from a migraine's, a receipt's and a
// batch's, so the iPhone tells it apart by the key (WatchInbox) and acts on it as on an answer given
// there: the question as the notification carried it, Yes or No, and when the person answered.
// JSON rather than bytes laid out by hand: the question is Codable already, as the notification
// carries it, and its dates are Doubles, which JSON writes so they read back to the bit. Only the
// question and the answer travel; the system encrypts user info between the paired devices.
extension RiskQuestionAnswer {
    /// The answer `userInfo` holds, as ``userInfo()`` wrote it.
    ///
    /// Keys other than the answer's are ignored.
    ///
    /// - Parameter userInfo: User info a watch session received.
    /// - Throws: ``MalformedUserInfo`` when `userInfo` holds no answer under its key, or one this
    ///   version can't read.
    public init(userInfo: [String: Data]) throws(MalformedUserInfo) {
        guard let data = userInfo[Self.userInfoKey],
              let answer = try? JSONDecoder().decode(RiskQuestionAnswer.self, from: data)
        else { throw MalformedUserInfo() }
        self = answer
    }

    /// The user info that carries this answer to the other device.
    ///
    /// - Returns: The answer, as JSON under its key.
    /// - Throws: `EncodingError` alone, when a date isn't finite, which no question a notification
    ///   carried and no answer the clock timed holds.
    public func userInfo() throws -> [String: Data] {
        // Sorted, so one answer is always the same bytes: the migraine sender counts a failed
        // transfer's tries by its user info.
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return [Self.userInfoKey: try encoder.encode(self)]
    }

    /// Whether `userInfo` is meant to hold an answer, whether or not it holds one that reads.
    ///
    /// - Parameter userInfo: User info a watch session received.
    /// - Returns: `true` when it has the answer's key.
    package static func isAnswer(_ userInfo: [String: Data]) -> Bool {
        userInfo[userInfoKey] != nil
    }

    /// The key an answer's user info holds it under.
    private static let userInfoKey = "riskQuestionAnswer"
}
