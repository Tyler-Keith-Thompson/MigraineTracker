import Foundation
import MigraineLog

// Carried in the notification's user info as JSON in one string, so the app's delegate reads back
// exactly what was asked, whenever the person answers, without the service remembering it. A
// notification stays on the device, so the kind it names never leaves it (charter D5).
/// What a notification asks the person: whether a kind of pain is here now, or whether it came
/// around an hour of the night just past.
public struct RiskQuestion: Hashable, Sendable, Codable {
    /// When the question is about.
    public enum Moment: Hashable, Sendable, Codable {
        /// Now: "Are you having a migraine?", asked at the time given.
        case now(askedAt: Date)
        /// An hour of the quiet hours just past: "Did you have a migraine around 2 AM?".
        case overnight(hour: Date)
    }

    /// The kind of pain asked about.
    public let kind: PainKind.Category
    /// When the question is about.
    public let moment: Moment

    /// The question about `kind` at `moment`.
    ///
    /// - Parameters:
    ///   - kind: The kind of pain asked about.
    ///   - moment: When the question is about.
    public init(kind: PainKind.Category, moment: Moment) {
        self.kind = kind
        self.moment = moment
    }

    /// The key the question is kept under in a notification's user info.
    static let userInfoKey = "riskQuestion"

    /// The user info a notification asking it carries.
    ///
    /// - Throws: `EncodingError` alone, which a kind's name never causes.
    package func userInfo() throws -> [String: String] {
        // Sorted, so one question always writes the same text.
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        // JSONEncoder writes UTF-8, so the text always reads back.
        guard let text = String(bytes: try encoder.encode(self), encoding: .utf8) else {
            throw EncodingError.invalidValue(self, EncodingError.Context(codingPath: [], debugDescription: "Not UTF-8"))
        }
        return [Self.userInfoKey: text]
    }

    /// The question a notification's `userInfo` carries.
    ///
    /// - Parameter userInfo: The notification's user info.
    /// - Throws: ``NotAnAnswer`` when it carries none, or one this version can't read.
    package init(userInfo: [AnyHashable: Any]) throws(NotAnAnswer) {
        guard let text = userInfo[Self.userInfoKey] as? String,
              let question = try? JSONDecoder().decode(RiskQuestion.self, from: Data(text.utf8)) else { throw NotAnAnswer() }
        self = question
    }
}
