public import Foundation

/// One member of an item as it was sent: its name, its value as text, and what it means in plain
/// words.
public struct SharedField: Sendable, Equatable, Identifiable {
    /// The member's name, as it was sent (`distinct_id`, `$screen_name`, `message`).
    public let name: String
    /// The value, as it was sent: a string as it is, a number or `true`/`false` as JSON writes it,
    /// an object or array as compact JSON.
    public let value: String
    /// What the member means, in one plain sentence.
    public let meaning: String

    /// The member's name, which no two fields of one item share.
    public var id: String { name }

    /// A field named `name`, holding `value`, which means `meaning`.
    public init(name: String, value: String, meaning: String) {
        self.name = name
        self.value = value
        self.meaning = meaning
    }
}

/// A JSON value as it was sent, read back to show it.
public enum SentValue: Sendable, Equatable, Decodable {
    /// A string.
    case string(String)
    /// A whole number.
    case integer(Int)
    /// A number with a fraction, or too large for a whole one.
    case number(Double)
    /// `true` or `false`.
    case boolean(Bool)
    /// `null`.
    case null
    /// An array.
    case array([SentValue])
    /// An object.
    case object([String: SentValue])

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        // Bool before the numbers, as Foundation reads `true` as 1 too; Int before Double, so a
        // whole number shows without a fraction.
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .boolean(value)
        } else if let value = try? container.decode(Int.self) {
            self = .integer(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([SentValue].self) {
            self = .array(value)
        } else {
            self = .object(try container.decode([String: SentValue].self))
        }
    }

    /// The object `json` holds.
    ///
    /// - Parameter json: A JSON object.
    /// - Returns: Its members, or nil when `json` isn't a JSON object.
    public static func object(in json: Data) -> [String: SentValue]? {
        guard case .object(let members)? = try? JSONDecoder().decode(SentValue.self, from: json) else { return nil }
        return members
    }

    /// The value as text: a string as it is, anything else as compact JSON with its keys sorted.
    public var text: String {
        switch self {
        case .string(let value): value
        case .integer(let value): String(value)
        case .number(let value): value.formatted(.number.grouping(.never).locale(Locale(identifier: "en_US_POSIX")))
        case .boolean(let value): value ? "true" : "false"
        case .null: "null"
        case .array(let values): "[" + values.map(\.json).joined(separator: ",") + "]"
        case .object(let members):
            "{" + members.keys.sorted().map { "\(SentValue.string($0).json):\(members[$0]?.json ?? "null")" }.joined(separator: ",") + "}"
        }
    }

    /// The value as compact JSON.
    private var json: String {
        guard case .string(let value) = self else { return text }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        let encoded = (try? encoder.encode(value)).flatMap { String(data: $0, encoding: .utf8) }
        return encoded ?? "\"\(value)\""
    }
}
