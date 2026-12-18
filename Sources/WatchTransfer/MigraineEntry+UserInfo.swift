import Foundation
import MigraineLog

// A key per field, each value a few bytes in a fixed layout: the identifier's 16 bytes, and each
// date as the bits of the Double `Date` keeps, most significant byte first, so the entry that
// arrives equals the one sent to the bit. Writing it can't fail, where an encoder's would be a
// `throws` no caller could do anything with. Keys this version doesn't know are ignored, so a field
// a later version adds travels to an earlier iPhone app without breaking it, and so does a severity
// it doesn't know, which arrives as none, as the log does with one synced in. Only the entry's own
// fields travel; the system encrypts user info between the paired devices.
// The kind travels as the JSON PainKind writes, by name; user info without one, from a watch app
// before kinds, holds a migraine. A kind this version can't read is malformed rather than read as a
// migraine, which would count it toward the migraine model: the watch keeps it and sends it again at
// its next launch, so it arrives once the iPhone app knows the kind.
extension MigraineEntry {
    /// The keys a migraine's user info holds each field under.
    private enum UserInfoKey {
        static let id = "id"
        static let start = "start"
        static let end = "end"
        static let severity = "severity"
        static let kind = "kind"
    }

    /// The migraine `userInfo` holds, as ``userInfo`` wrote it.
    ///
    /// A severity this version doesn't know is read as none, no kind as a migraine, and keys it
    /// doesn't know are ignored.
    ///
    /// - Parameter userInfo: User info a watch session received or delivered.
    /// - Throws: ``MalformedUserInfo`` when `userInfo` lacks the identifier or the start, holds a
    ///   field that isn't laid out as ``userInfo`` lays it out, a time that isn't finite, or a kind
    ///   this version doesn't know.
    public init(userInfo: [String: Data]) throws(MalformedUserInfo) {
        guard let id = userInfo[UserInfoKey.id].flatMap(UUID.init(bytes:)),
              let start = userInfo[UserInfoKey.start].flatMap(Date.init(bytes:))
        else { throw MalformedUserInfo() }
        let end: Date?
        if let bytes = userInfo[UserInfoKey.end] {
            guard let date = Date(bytes: bytes) else { throw MalformedUserInfo() }
            end = date
        } else {
            end = nil
        }
        let kind: PainKind
        if let bytes = userInfo[UserInfoKey.kind] {
            guard let decoded = try? JSONDecoder().decode(PainKind.self, from: bytes) else { throw MalformedUserInfo() }
            kind = decoded
        } else {
            kind = .migraine
        }
        self.init(
            id: id,
            start: start,
            end: end,
            severity: userInfo[UserInfoKey.severity].flatMap(Severity.init(name:)),
            kind: kind
        )
    }

    /// The user info that carries this entry to the other device: its identifier, start and kind,
    /// and end and severity when it has them.
    public var userInfo: [String: Data] {
        var userInfo = [UserInfoKey.id: id.bytes, UserInfoKey.start: start.bytes]
        userInfo[UserInfoKey.end] = end?.bytes
        userInfo[UserInfoKey.severity] = severity?.name
        // Encoding a kind can't fail: it is strings under fixed keys. Were it to, the entry would
        // travel without one and arrive as a migraine rather than not at all.
        userInfo[UserInfoKey.kind] = try? JSONEncoder.sortingKeys.encode(kind)
        return userInfo
    }
}

extension MigraineEntry.Severity {
    // By name rather than a code, so a reader of the bytes sees which, and a later severity can't
    // be mistaken for one of these.
    /// The UTF-8 bytes of the severity's name.
    fileprivate var name: Data {
        switch self {
        case .mild: Data("mild".utf8)
        case .moderate: Data("moderate".utf8)
        case .severe: Data("severe".utf8)
        }
    }

    /// The severity whose name `bytes` hold, or nil when they name none this version knows.
    fileprivate init?(name bytes: Data) {
        guard let severity = Self.allCases.first(where: { $0.name == bytes }) else { return nil }
        self = severity
    }
}

extension Date {
    /// The bits of the seconds since 2001 the date keeps, most significant byte first.
    fileprivate var bytes: Data {
        withUnsafeBytes(of: timeIntervalSinceReferenceDate.bitPattern.bigEndian) { Data($0) }
    }

    // A time that isn't finite is no time a migraine started or ended at, and the log can't file it.
    /// The date whose bits `bytes` hold, as ``bytes`` writes them, or nil when they aren't 8 bytes or
    /// aren't a finite number of seconds.
    fileprivate init?(bytes: Data) {
        guard bytes.count == 8 else { return nil }
        let seconds = Double(bitPattern: bytes.reduce(0) { $0 << 8 | UInt64($1) })
        guard seconds.isFinite else { return nil }
        self.init(timeIntervalSinceReferenceDate: seconds)
    }
}

extension JSONEncoder {
    // Sorted, so the same entry is always the same bytes: the sender counts a transfer's tries by
    // its user info.
    /// An encoder that writes each object's keys in order.
    fileprivate static var sortingKeys: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return encoder
    }
}
