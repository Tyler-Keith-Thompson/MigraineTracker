import Hunches
import MigraineLog
import PressureHistory

/// What a ``CloudRecord`` holds, sealed in its payload, among the kinds this version reads.
package enum RecordKind: String, Sendable, CaseIterable {
    /// A pressure reading as the history keeps it.
    case reading
    /// An hour of the barometer's readings, summed up.
    case hourly
    /// An entry of the migraine log, or its tombstone.
    case entry
    /// A hunch the person wrote, or its tombstone.
    case hunch

    /// The newest layout of this kind this version reads, and writes.
    package var layout: Int {
        switch self {
        case .reading: PressureHistoryRecord.Kind.reading.layout
        case .hourly: PressureHistoryRecord.Kind.hourly.layout
        case .entry: MigraineLogRecord.layout
        case .hunch: HunchRecord.layout
        }
    }

    /// The kind of a history record of `kind`.
    package init(_ kind: PressureHistoryRecord.Kind) {
        switch kind {
        case .reading: self = .reading
        case .hourly: self = .hourly
        }
    }

    /// Whether this version reads what `opened` holds: one of its kinds, in a layout no later than
    /// it writes.
    package static func reads(_ opened: SyncEnvelope.Opened) -> RecordKind? {
        guard let kind = RecordKind(rawValue: opened.kind), opened.layout <= kind.layout else { return nil }
        return kind
    }
}
