import Foundation

// A limit in bytes rather than characters: a sealed entry keeps the name in a slot of fixed length,
// so every entry seals to the same length whatever it holds, and a character can take any number of
// bytes. 64 bytes hold 64 letters of the Latin alphabet and 21 or more of any script, enough for a
// short name ("Sinus pain", "Fibromyalgia flare").
/// The name a person gives a kind of pain the app has no name for: trimmed of spaces and line breaks
/// at its ends, never empty, and at most ``maximumByteCount`` bytes of UTF-8.
public struct PainName: Sendable, Hashable, CustomStringConvertible {
    /// The most bytes of UTF-8 a name takes.
    public static let maximumByteCount = 64

    /// The name, trimmed.
    public let description: String

    /// The name `text` holds, trimmed of spaces and line breaks at its ends.
    ///
    /// - Parameter text: The name as the person typed it.
    /// - Throws: ``InvalidPainName/empty`` when nothing is left once it is trimmed, or
    ///   ``InvalidPainName/tooLong`` when what is left takes more than ``maximumByteCount`` bytes of
    ///   UTF-8.
    public init(_ text: String) throws(InvalidPainName) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw .empty }
        guard trimmed.utf8.count <= Self.maximumByteCount else { throw .tooLong }
        description = trimmed
    }
}

/// Why text isn't a ``PainName``.
public enum InvalidPainName: Error, Sendable, Hashable {
    /// Nothing is left once spaces and line breaks are trimmed from its ends.
    case empty
    /// It takes more than ``PainName/maximumByteCount`` bytes of UTF-8 once trimmed.
    case tooLong
}
