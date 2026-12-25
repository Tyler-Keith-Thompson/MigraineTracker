import EnvelopeEncryption
import Foundation

/// A ``ReceivedMovementHour`` sealed with AES-256-GCM under a data key, and the key's identifier in the
/// clear, so the hour opens with the key it names.
struct SealedMovementHour: Sendable, Equatable, Codable {
    /// The identifier of the key the hour is sealed under.
    let keyIdentifier: Data
    /// The JSON of the hour and when it arrived, sealed.
    let sealed: Data

    // Bound to its purpose, so no other record sealed under the same key opens as one of these.
    /// What every sealed hour authenticates.
    static let label = Data("MovementHour".utf8)

    /// `hour`, sealed under `key`.
    ///
    /// - Throws: ``MovementHourStoreError/cannotSave`` when it can't be encoded or sealed.
    init(_ hour: ReceivedMovementHour, sealedWith key: DataKey) throws(MovementHourStoreError) {
        do {
            keyIdentifier = key.identifier
            sealed = try key.seal(JSONEncoder().encode(hour), authenticating: Self.label)
        } catch {
            throw .cannotSave
        }
    }

    /// The hour, opened with `key`.
    ///
    /// - Returns: The hour, or nil when it doesn't open with `key` or doesn't decode.
    func opened(with key: DataKey) -> ReceivedMovementHour? {
        guard let json = try? key.open(sealed, authenticating: Self.label) else { return nil }
        return try? JSONDecoder().decode(ReceivedMovementHour.self, from: json)
    }
}
