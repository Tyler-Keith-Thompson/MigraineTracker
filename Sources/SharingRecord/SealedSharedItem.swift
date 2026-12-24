import EnvelopeEncryption
import Foundation

/// A ``SharedItem`` sealed with AES-256-GCM under a data key, and the key's identifier in the
/// clear, so the item opens with the key it names.
struct SealedSharedItem: Sendable, Equatable, Codable {
    /// The identifier of the key the item is sealed under.
    let keyIdentifier: Data
    /// The item's JSON, sealed.
    let sealed: Data

    // Bound to its purpose, so no other record sealed under the same key opens as one of these.
    /// What every sealed item authenticates.
    static let label = Data("SharedItem".utf8)

    /// `item`, sealed under `key`.
    ///
    /// - Throws: ``SharingRecordError/cannotSave`` when it can't be encoded or sealed.
    init(_ item: SharedItem, sealedWith key: DataKey) throws(SharingRecordError) {
        do {
            keyIdentifier = key.identifier
            sealed = try key.seal(JSONEncoder().encode(item), authenticating: Self.label)
        } catch {
            throw .cannotSave
        }
    }

    /// The item, opened with `key`.
    ///
    /// - Returns: The item, or nil when it doesn't open with `key` or doesn't decode.
    func opened(with key: DataKey) -> SharedItem? {
        guard let json = try? key.open(sealed, authenticating: Self.label) else { return nil }
        return try? JSONDecoder().decode(SharedItem.self, from: json)
    }
}
