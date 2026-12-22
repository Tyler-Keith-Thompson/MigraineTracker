import EnvelopeEncryption
import Foundation
import MigraineLog

// Sealed as the migraine log seals an entry, under the same data key: everything about the hunch
// together under AES-256-GCM (its identifier, the kinds it is about, its conditions, when it last
// changed and whether it is a tombstone), bound to a label so a reading or an entry sealed under the
// same key won't open as a hunch. Nothing is kept in the clear but the record's random name, whether
// the person's other devices hold it and the key's identifier: a hunch is read whole, never by
// range, so it has no hour to file it by.
// Every hunch seals to the same length, whatever it is about and however many conditions it holds:
// the plaintext is a fixed binary layout with a slot for each of the three conditions and for the
// name of another kind of pain, behind a count and a length, so the ciphertext's length tells
// nothing about the hunch. A tombstone takes the same length, keeping the identifier and the time.
/// One hunch, or its tombstone, as the store keeps it: its record's name, whether the person's other
/// devices hold it, and the hunch sealed under the data key it names.
struct SealedHunch: Sendable, Hashable, Codable {
    /// The record's name on every device that holds it.
    let name: String
    /// The ``/EnvelopeEncryption/DataKey/identifier`` of the key the hunch is sealed under.
    var keyIdentifier: Data
    /// The hunch, sealed.
    var sealed: Data
    /// Whether the person's other devices hold this version of the record.
    var synced: Bool

    /// `hunch` sealed under `dataKey`, changed at `modified`, under a new name and not synced.
    ///
    /// - Throws: ``HunchStoreError/cannotSave`` when it can't be sealed.
    init(_ hunch: Hunch, modified: Date, sealedWith dataKey: DataKey) throws(HunchStoreError) {
        name = UUID().uuidString
        keyIdentifier = dataKey.identifier
        sealed = try Self.seal(Plaintext(hunch, modified: modified), with: dataKey)
        synced = false
    }

    /// The record another of the person's devices sent, kept as it came and synced.
    init(_ record: HunchRecord) {
        name = record.name
        keyIdentifier = record.keyIdentifier
        sealed = record.sealed
        synced = true
    }

    /// The record as it travels to the person's other devices.
    var record: HunchRecord {
        HunchRecord(name: name, keyIdentifier: keyIdentifier, sealed: sealed)
    }

    /// What this record holds, opened with `dataKey`: the hunch or its tombstone, and the version the
    /// last writer wins by.
    ///
    /// - Throws: ``HunchStoreError/wrongDataKey`` when it was sealed under another key, or
    ///   ``HunchStoreError/damagedHunch`` when it was changed after it was sealed or holds a layout
    ///   this version doesn't read.
    func opened(with dataKey: DataKey) throws(HunchStoreError) -> OpenedHunch {
        guard keyIdentifier == dataKey.identifier else { throw .wrongDataKey }
        let message: Data
        do {
            message = try dataKey.open(sealed, authenticating: Self.authenticatedData)
        } catch {
            throw .damagedHunch
        }
        let plaintext = try Plaintext(message)
        return OpenedHunch(
            id: plaintext.id,
            hunch: plaintext.hunch,
            version: EntryVersion(modified: plaintext.modified, isDeleted: plaintext.hunch == nil, plaintext: message)
        )
    }

    // In place rather than as a new record in this one's stead, so the record keeps its name on
    // every device.
    /// Seals `hunch`, changed at `modified`, in place of what this record holds, under `dataKey`; the
    /// record is then not synced.
    ///
    /// - Throws: ``HunchStoreError/cannotSave`` when it can't be sealed; the record is then as it
    ///   was.
    mutating func reseal(_ hunch: Hunch, modified: Date, with dataKey: DataKey) throws(HunchStoreError) {
        sealed = try Self.seal(Plaintext(hunch, modified: modified), with: dataKey)
        synced = false
    }

    /// Seals the tombstone of the hunch identified by `id`, deleted at `modified`, in place of what
    /// this record holds, under `dataKey`; the record is then not synced.
    ///
    /// - Throws: ``HunchStoreError/cannotSave`` when it can't be sealed; the record is then as it
    ///   was.
    mutating func resealAsDeleted(_ id: UUID, modified: Date, with dataKey: DataKey) throws(HunchStoreError) {
        sealed = try Self.seal(Plaintext(deleting: id, modified: modified), with: dataKey)
        synced = false
    }

    private static func seal(_ plaintext: Plaintext, with dataKey: DataKey) throws(HunchStoreError) -> Data {
        do {
            return try dataKey.seal(plaintext.bytes, authenticating: authenticatedData)
        } catch {
            throw .cannotSave
        }
    }

    /// What a hunch is sealed bound to: the label's length, then the label.
    private static let authenticatedData = Data([UInt8(Data.authenticationLabel.count)]) + Data.authenticationLabel
}

/// What a record holds, opened.
struct OpenedHunch {
    /// The identifier of the hunch, or of the one deleted.
    let id: UUID
    /// The hunch, or nil when the record holds its tombstone.
    let hunch: Hunch?
    /// What the last writer wins by.
    let version: EntryVersion
}

extension Data {
    /// What names a sealed hunch's authenticated data as a hunch's.
    fileprivate static let authenticationLabel = Data("SealedHunch".utf8)
}

extension SealedHunch {
    // Big-endian fields at fixed offsets, the same for every hunch:
    // layout (1) | identifier (16) | kind (1) | name's length (1) | name (64) | conditions (1)
    //   | three conditions of series (1), measure (1), direction (1) and threshold (8)
    //   | modified (8) | deleted (1).
    // Kind 0 is every kind; 1 to 5 are a category's kind as an entry codes it (migraine, headache,
    // joint pain, back pain, another kind with its name), joint pain with no location, as a category
    // has none. A slot past the count is zeros. "Modified" is when the person last changed the
    // hunch, in seconds since 2001, which the last writer wins by; "deleted" is 1 for the tombstone of
    // one they removed, which keeps the identifier and the time and zeros everything else.
    // A code this version doesn't know, a threshold no condition holds, or a slot that isn't zeros
    // where it should be, is a damaged hunch: only a later version writes what this one doesn't
    // know, and it writes a later layout, which the sync keeps apart, unread (HunchRecord.layout).
    /// The hunch as it is sealed.
    fileprivate struct Plaintext {
        /// The layout this version writes, the first byte.
        static let layout = UInt8(HunchRecord.layout)
        /// The bytes every hunch's plaintext takes.
        static let byteCount = 126
        /// The bytes a condition takes.
        static let conditionByteCount = 11

        /// The hunch's identifier.
        var id: UUID
        /// The hunch, or nil for a tombstone.
        var hunch: Hunch?
        /// When the person last changed it, in seconds since 2001.
        var modified: Double

        /// What `hunch` holds, changed at `modified`.
        init(_ hunch: Hunch, modified: Date) {
            id = hunch.id
            self.hunch = hunch
            self.modified = modified.timeIntervalSinceReferenceDate
        }

        /// The tombstone of the hunch identified by `id`, deleted at `modified`.
        init(deleting id: UUID, modified: Date) {
            self.id = id
            hunch = nil
            self.modified = modified.timeIntervalSinceReferenceDate
        }

        /// The plaintext `bytes` lay out.
        ///
        /// - Throws: ``HunchStoreError/damagedHunch`` when they aren't laid out as ``bytes`` lays a
        ///   plaintext out.
        init(_ data: Data) throws(HunchStoreError) {
            let bytes = [UInt8](data)
            guard bytes.count == Self.byteCount, bytes[0] == Self.layout, bytes[125] <= 1 else { throw .damagedHunch }
            id = UUID(uuid: (
                bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7], bytes[8],
                bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15], bytes[16]
            ))
            modified = Double(bigEndian: bytes[117 ..< 125])
            guard bytes[125] == 0 else {
                guard bytes[17 ..< 117].allSatisfy({ $0 == 0 }) else { throw .damagedHunch }
                hunch = nil
                return
            }
            let kinds = try PainKindFilter(code: bytes[17], name: bytes[18 ..< 83])
            let count = Int(bytes[83])
            guard (1 ... Hunch.maximumConditionCount).contains(count) else { throw .damagedHunch }
            var conditions: [HunchCondition] = []
            for slot in 0 ..< Hunch.maximumConditionCount {
                let start = 84 + slot * Self.conditionByteCount
                let field = bytes[start ..< start + Self.conditionByteCount]
                if slot < count {
                    conditions.append(try HunchCondition(field))
                } else if !field.allSatisfy({ $0 == 0 }) {
                    throw .damagedHunch
                }
            }
            do {
                hunch = try Hunch(id: id, kinds: kinds, conditions: conditions)
            } catch {
                throw .damagedHunch
            }
        }

        /// The layout, then each field in turn.
        var bytes: Data {
            let header = Data([Self.layout]) + withUnsafeBytes(of: id.uuid) { Data($0) }
            let body: Data
            if let hunch {
                let conditions = hunch.conditions.map(\.bytes).reduce(Data(), +)
                let empty = Data(count: (Hunch.maximumConditionCount - hunch.conditions.count) * Self.conditionByteCount)
                body = hunch.kinds.bytes + Data([UInt8(hunch.conditions.count)]) + conditions + empty
            } else {
                body = Data(count: 100)
            }
            return header + body + modified.bigEndianBytes + Data([hunch == nil ? 1 : 0])
        }
    }
}

extension PainKindFilter {
    // A byte per kind, as an entry codes its kind, 0 for every kind; the name as its UTF-8 bytes,
    // which PainName holds to the slot's 64.
    /// The kinds as a sealed hunch lays them out: the kind's code, the name's length, and the name
    /// padded with zeros to its slot.
    fileprivate var bytes: Data {
        let name: Data
        if case .only(let category) = self, case .other(let painName) = category.kind {
            name = Data(painName.description.utf8)
        } else {
            name = Data()
        }
        return Data([code, UInt8(name.count)]) + name + Data(count: PainName.maximumByteCount - name.count)
    }

    /// The byte a sealed hunch names the kinds by.
    private var code: UInt8 {
        guard case .only(let category) = self else { return 0 }
        switch category.kind {
        case .migraine: return 1
        case .headache: return 2
        case .jointPain: return 3
        case .backPain: return 4
        case .other: return 5
        }
    }

    /// The kinds a sealed hunch's `code` and `name` slot lay out.
    ///
    /// - Throws: ``HunchStoreError/damagedHunch`` for a code this version doesn't know, or a name
    ///   slot that doesn't hold a name where one goes, holds one where none does, or isn't padded
    ///   with zeros.
    fileprivate init(code: UInt8, name slot: ArraySlice<UInt8>) throws(HunchStoreError) {
        let length = Int(slot[slot.startIndex])
        let name = slot.dropFirst().prefix(length)
        guard length <= PainName.maximumByteCount, slot.dropFirst(1 + length).allSatisfy({ $0 == 0 }), code == 5 || length == 0 else {
            throw .damagedHunch
        }
        switch code {
        case 0: self = .all
        case 1: self = .only(PainKind.migraine.category)
        case 2: self = .only(PainKind.headache.category)
        case 3: self = .only(PainKind.jointPain(nil).category)
        case 4: self = .only(PainKind.backPain.category)
        case 5:
            guard let text = String(bytes: name, encoding: .utf8), let painName = try? PainName(text), painName.description == text else {
                throw .damagedHunch
            }
            self = .only(PainKind.other(name: painName).category)
        default: throw .damagedHunch
        }
    }
}

extension HunchCondition {
    // A byte per series, measure and direction, never reused, none of them 0, so an empty slot of
    // zeros is never a condition.
    /// The condition as a sealed hunch lays it out: series, measure, direction, then the threshold.
    fileprivate var bytes: Data {
        Data([series.code, measure.code, direction.code]) + threshold.bigEndianBytes
    }

    /// The condition a sealed hunch's slot lays out.
    ///
    /// - Throws: ``HunchStoreError/damagedHunch`` for a code this version doesn't know or a threshold
    ///   no condition holds.
    fileprivate init(_ slot: ArraySlice<UInt8>) throws(HunchStoreError) {
        let start = slot.startIndex
        guard let series = Series.allCases.first(where: { $0.code == slot[start] }),
              let measure = Measure.allCases.first(where: { $0.code == slot[start + 1] }),
              let direction = Direction.allCases.first(where: { $0.code == slot[start + 2] }) else {
            throw .damagedHunch
        }
        do {
            try self.init(series: series, measure: measure, direction: direction, threshold: Double(bigEndian: slot[(start + 3) ..< (start + 11)]))
        } catch {
            throw .damagedHunch
        }
    }
}

extension HunchCondition.Series {
    /// The byte a sealed hunch names the series by.
    fileprivate var code: UInt8 {
        switch self {
        case .weatherPressure: 1
        case .barometer: 2
        case .temperature: 3
        case .relativeHumidity: 4
        case .usAirQualityIndex: 5
        }
    }
}

extension HunchCondition.Measure {
    /// The byte a sealed hunch names the measure by.
    fileprivate var code: UInt8 {
        switch self {
        case .level: 1
        case .threeHourChange: 2
        case .sixHourChange: 3
        case .twelveHourChange: 4
        case .twentyFourHourChange: 5
        }
    }
}

extension HunchCondition.Direction {
    /// The byte a sealed hunch names the direction by.
    fileprivate var code: UInt8 {
        switch self {
        case .atOrBelow: 1
        case .atOrAbove: 2
        }
    }
}

extension Double {
    /// The double's bits, most significant byte first.
    fileprivate var bigEndianBytes: Data {
        withUnsafeBytes(of: bitPattern.bigEndian) { Data($0) }
    }

    /// The double whose bits `bytes` hold, most significant byte first.
    ///
    /// - Parameter bytes: Eight bytes.
    fileprivate init(bigEndian bytes: ArraySlice<UInt8>) {
        self.init(bitPattern: bytes.reduce(0) { $0 << 8 | UInt64($1) })
    }
}
