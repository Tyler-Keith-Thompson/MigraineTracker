import CryptoKit
import Foundation
import Hunches

// The conditions digested into the key rather than the hunch's identifier alone: a hunch changed to
// another rule is a rule the person was never told of, so its day of silence starts over, and one
// kept unchanged keeps it. SHA-256 rather than Hasher, whose seed changes with each launch, so a key
// kept in the file finds its hunch again. Its kinds are left out, as no notification reads them.
// Rejected: each hunch's conditions kept beside its date, a change to the file's format for what the
// key already says; and clearing the record as the hunch is kept, which the hunch store, apart from
// the risk service, can't reach.
extension Hunch {
    /// The identifier the hunches' alert record keeps it by: its own identifier and its conditions,
    /// digested, so the same hunch with other conditions has another.
    var alertIdentifier: UUID {
        var bytes = withUnsafeBytes(of: id.uuid) { Data($0) }
        for condition in conditions {
            bytes.append(Data("\(condition.series)|\(condition.measure)|\(condition.direction)|".utf8))
            withUnsafeBytes(of: condition.threshold.bitPattern.bigEndian) { bytes.append(contentsOf: $0) }
        }
        let digest = Data(SHA256.hash(data: bytes))
        return UUID(uuid: digest.withUnsafeBytes { $0.loadUnaligned(as: uuid_t.self) })
    }
}
