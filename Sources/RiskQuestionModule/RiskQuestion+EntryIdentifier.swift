import CryptoKit
import Foundation
import MigraineLog

// Name-based (RFC 9562 version 5, SHA-1) rather than random: the notification's delegate can be
// called twice for one answer, and the same question then names the same entry, which the answer
// handler logs once; and a Yes on the watch names the entry the iPhone's Yes to the same question
// would, so the iPhone keeps one. SHA-1 because version 5 is defined over it; the identifier is no secret and
// needs no collision resistance beyond telling questions apart. The kind by its notification's
// identifier, which folds another kind's name as the category compares it, and the moment by the
// exact bits of its date, so no rounding makes two questions one.
extension RiskQuestion {
    /// The namespace the identifiers of entries a Yes logs are made in.
    private static let entryNamespace = UUID(uuid: (
        0x6D, 0x1E, 0x2B, 0x9A, 0x4C, 0x37, 0x4F, 0x0E, 0x9B, 0x51, 0x2A, 0x8C, 0x7F, 0x03, 0xD4, 0x66
    ))

    /// The identifier of the entry a Yes to this question logs: the same for the same question, and
    /// another for any other kind or moment.
    package var entryIdentifier: UUID {
        var name = withUnsafeBytes(of: Self.entryNamespace.uuid) { Data($0) }
        name.append(Data(kind.notificationIdentifier.utf8))
        switch moment {
        case .now(let askedAt):
            name.append(Data("|now|".utf8))
            withUnsafeBytes(of: askedAt.timeIntervalSinceReferenceDate.bitPattern.bigEndian) { name.append(contentsOf: $0) }
        case .overnight(let hour):
            name.append(Data("|overnight|".utf8))
            withUnsafeBytes(of: hour.timeIntervalSinceReferenceDate.bitPattern.bigEndian) { name.append(contentsOf: $0) }
        }
        var bytes = Array(Insecure.SHA1.hash(data: name).prefix(16))
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return UUID(uuid: bytes.withUnsafeBytes { $0.loadUnaligned(as: uuid_t.self) })
    }
}
