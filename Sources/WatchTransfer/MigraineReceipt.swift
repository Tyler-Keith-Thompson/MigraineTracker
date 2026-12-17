import Foundation

// Its own key, "received", rather than a migraine's "id": the two kinds of user info travel opposite
// ways, and a reader that finds the wrong kind reads it as malformed rather than as the other.
// The identifier alone travels: the watch looks the migraine up in its own log, which holds only the
// few it hasn't heard back about.
/// The iPhone's word to the watch that it has kept a migraine the watch sent: the migraine's
/// identifier, sent back once the iPhone's log holds it.
///
/// The watch removes its copy of a migraine only when the receipt for it arrives, so a migraine the
/// iPhone couldn't keep stays on the watch and is sent again.
public struct MigraineReceipt: Sendable, Hashable {
    /// The identifier of the migraine the iPhone kept.
    public let id: UUID

    /// A receipt for the migraine with identifier `id`.
    ///
    /// - Parameter id: The identifier of the migraine the iPhone kept.
    public init(id: UUID) {
        self.id = id
    }

    /// The receipt `userInfo` holds, as ``userInfo`` wrote it.
    ///
    /// Keys other than the receipt's are ignored.
    ///
    /// - Parameter userInfo: User info a watch session received.
    /// - Throws: ``MalformedUserInfo`` when `userInfo` holds no identifier under the receipt's key,
    ///   or one that isn't 16 bytes.
    public init(userInfo: [String: Data]) throws(MalformedUserInfo) {
        guard let id = userInfo[Self.key].flatMap(UUID.init(bytes:)) else { throw MalformedUserInfo() }
        self.init(id: id)
    }

    /// The user info that carries this receipt to the watch: the migraine's identifier, in 16 bytes.
    public var userInfo: [String: Data] {
        [Self.key: id.bytes]
    }

    /// The key a receipt's user info holds the identifier under.
    private static let key = "received"
}
