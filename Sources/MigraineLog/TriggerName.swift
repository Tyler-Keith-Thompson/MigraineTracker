import Foundation

// PainName's rules, written again rather than shared: the two names are kept in slots of their own
// and refused for reasons the screens word apart, and a type for both would name neither. The
// limit is in bytes for PainName's reason: a sealed entry keeps the name in a slot of fixed length.
/// The name a person gives a trigger the app doesn't list: trimmed of spaces and line breaks at its
/// ends, never empty, and at most ``maximumByteCount`` bytes of UTF-8.
public struct TriggerName: Sendable, Hashable, CustomStringConvertible {
    /// The most bytes of UTF-8 a name takes.
    public static let maximumByteCount = 64

    /// The name, trimmed.
    public let description: String

    /// The name `text` holds, trimmed of spaces and line breaks at its ends.
    ///
    /// - Parameter text: The name as the person typed it.
    /// - Throws: ``InvalidTriggerName/empty`` when nothing is left once it is trimmed, or
    ///   ``InvalidTriggerName/tooLong`` when what is left takes more than ``maximumByteCount`` bytes
    ///   of UTF-8.
    public init(_ text: String) throws(InvalidTriggerName) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw .empty }
        guard trimmed.utf8.count <= Self.maximumByteCount else { throw .tooLong }
        description = trimmed
    }
}

/// Why text isn't a ``TriggerName``.
public enum InvalidTriggerName: Error, Sendable, Hashable {
    /// Nothing is left once spaces and line breaks are trimmed from its ends.
    case empty
    /// It takes more than ``TriggerName/maximumByteCount`` bytes of UTF-8 once trimmed.
    case tooLong
}
