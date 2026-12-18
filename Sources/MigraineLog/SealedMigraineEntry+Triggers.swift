import Foundation

// How a sealed entry lays out its triggers (layout 3, SealedMigraineEntry.swift): a byte with a bit
// for each listed trigger, then the other trigger's name as the kind's name is kept, its length and
// a slot of 64 bytes padded with zeros. Apart from the entry's own file, whose planted bugs count
// the occurrences of what it holds.
extension Triggers {
    /// The triggers as a sealed entry lays them out: their bits, the other's name's length, and the
    /// name padded with zeros to its slot.
    var sealedBytes: Data {
        let name = Data(other?.description.utf8 ?? "".utf8)
        let mask = common.reduce(UInt8(0)) { $0 | $1.bit }
        return Data([mask, UInt8(name.count)]) + name + Data(count: TriggerName.maximumByteCount - name.count)
    }

    // Every bit of the byte is a trigger's, so no code is unknown; a later trigger needs a later
    // layout, which this version reads as damaged.
    /// The triggers a sealed entry's `code`, a bit for each listed one, and `name` slot lay out.
    ///
    /// - Throws: ``MigraineLogError/damagedEntry`` for a name slot that doesn't hold a name where one
    ///   goes, or isn't padded with zeros.
    init(code: UInt8, name slot: ArraySlice<UInt8>) throws(MigraineLogError) {
        let common = Set(Trigger.allCases.filter { code & $0.bit != 0 })
        let length = Int(slot[slot.startIndex])
        let bytes = slot.dropFirst().prefix(length)
        guard length <= TriggerName.maximumByteCount, slot.dropFirst(1 + length).allSatisfy({ $0 == 0 }) else {
            throw .damagedEntry
        }
        guard length > 0 else {
            self.init(common)
            return
        }
        guard let text = String(bytes: bytes, encoding: .utf8), let name = try? TriggerName(text), name.description == text else {
            throw .damagedEntry
        }
        self.init(common, other: name)
    }
}

extension Trigger {
    // A bit per trigger, never reused; a later trigger takes a bit of its own in a later layout.
    /// The bit a sealed entry marks the trigger with.
    fileprivate var bit: UInt8 {
        switch self {
        case .poorSleep: 1 << 0
        case .stress: 1 << 1
        case .alcohol: 1 << 2
        case .caffeine: 1 << 3
        case .skippedMeal: 1 << 4
        case .period: 1 << 5
        case .brightLight: 1 << 6
        case .strongSmell: 1 << 7
        }
    }
}
