import Foundation

/// One record of the pressure history as it travels between the person's devices: a reading or an
/// hourly summary sealed as the store keeps it, never opened on the way.
///
/// What it holds stays sealed under the data key the record names; the hour it is filed in is needed
/// to open it, so whatever carries the record seals the hour too.
public struct PressureHistoryRecord: Sendable, Hashable {
    /// What a record holds.
    public enum Kind: Sendable, Hashable, CaseIterable {
        /// A reading as it was taken.
        case reading
        /// An hour of the barometer's readings, summed up.
        case hourly

        /// The layout of the newest records of this kind this version seals; a record from a
        /// device that seals a later one may hold what this version can't read.
        public var layout: Int {
            switch self {
            case .reading: 6
            case .hourly: 2
            }
        }
    }

    /// The record's name, the same on every device that holds it: random, and naming nothing about
    /// what it holds.
    public let name: String
    /// What it holds.
    public let kind: Kind
    /// The hours from 1970 to when the reading was taken or the hour began, rounded down, which the
    /// record is sealed bound to.
    public let hour: Int
    /// The ``/EnvelopeEncryption/DataKey/identifier`` of the key it is sealed under.
    public let keyIdentifier: Data
    /// The reading or summary, sealed.
    public let sealed: Data

    /// A record as the store keeps it.
    ///
    /// - Parameters:
    ///   - name: The record's name.
    ///   - kind: What it holds.
    ///   - hour: The hour it is filed in.
    ///   - keyIdentifier: The identifier of the key it is sealed under.
    ///   - sealed: What it holds, sealed.
    public init(name: String, kind: Kind, hour: Int, keyIdentifier: Data, sealed: Data) {
        self.name = name
        self.kind = kind
        self.hour = hour
        self.keyIdentifier = keyIdentifier
        self.sealed = sealed
    }
}
