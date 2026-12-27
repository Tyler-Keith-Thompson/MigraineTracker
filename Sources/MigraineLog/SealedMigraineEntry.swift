import EnvelopeEncryption
import Foundation
import SwiftData

// Sealed as PressureHistory seals a reading, under the same data key: everything about the entry
// together under AES-256-GCM (its identifier, start, end, severity, kind and triggers), and only the hour it
// started in kept in the clear, so a range query is a predicate on an index rather than a decrypt
// of the whole log; the entries of the hours at the range's ends are opened and filtered by their
// exact start. What the hour gives away is that the person logged something then, to the hour.
// Rejected: sealing the hour too, which makes every query open the whole log, and a clear exact
// start, which says to the second when the person had a migraine.
// One sealed message per entry rather than one per field: fields can't be swapped between entries,
// and one nonce and tag per entry.
// The hour and a label are the authenticated data, so a sealed entry moved to another hour, or a
// pressure reading sealed under the same key passed off as a migraine, won't open. The label goes
// first with its length before it, so no other label and hour make the same bytes.
// Every entry seals to the same length, ended or not, with a severity or not, and whatever its kind,
// its triggers and the names the person gave them: the plaintext is a fixed binary layout that
// always holds an end, a severity, a mask of triggers and a slot for each name, behind a flag,
// codes and lengths that say what is there, so the ciphertext's length tells nothing about the
// entry.
// A record keeps its sync bookkeeping in the clear beside the sealed entry: a random name, the
// same on every device that holds the record, and whether this device's version of it has reached
// the person's other devices. Neither says anything about the entry. A record isn't deleted when
// the person deletes its entry: it is sealed again as a tombstone, which travels to the other
// devices as any change does, so the entry can't come back from one that still held it.
// SwiftData's own rules for a model are kept as they were: a default for each property and no
// relationships, so a store from before the bookkeeping opens by lightweight migration, each of its
// records with no name yet and not synced.
/// One entry as the store keeps it: sealed under the data key, filed by the hour it started in.
@Model
final class SealedMigraineEntry {
    #Index<SealedMigraineEntry>([\.hour])

    /// The hours from 1970 to when the migraine started, rounded down.
    var hour: Int = 0
    /// The ``/EnvelopeEncryption/DataKey/identifier`` of the key the entry is sealed under.
    var keyIdentifier = Data()
    /// The entry, sealed.
    var sealed = Data()
    /// The record's name on every device that holds it, or empty for a record kept before records
    /// had one, which ``MigraineLogModelActor/unsyncedRecords(limit:)`` names.
    var syncName = ""
    /// Whether the person's other devices hold this version of the record.
    var synced = false

    /// `entry` sealed under `dataKey`, changed at `modified`, under a new name and not synced.
    ///
    /// - Throws: ``MigraineLogError/cannotSave`` when it can't be sealed.
    init(_ entry: MigraineEntry, modified: Date, sealedWith dataKey: DataKey) throws(MigraineLogError) {
        let hour = Self.hour(of: entry.start)
        do {
            sealed = try dataKey.seal(Plaintext(entry, modified: modified).bytes, authenticating: Self.authenticatedData(hour: hour))
        } catch {
            throw .cannotSave
        }
        self.hour = hour
        keyIdentifier = dataKey.identifier
        syncName = UUID().uuidString
    }

    /// The record another of the person's devices sent, kept as it came and synced.
    init(_ record: MigraineLogRecord) {
        hour = record.hour
        keyIdentifier = record.keyIdentifier
        sealed = record.sealed
        syncName = record.name
        synced = true
    }

    /// The entry this record holds, opened with `dataKey`, or nil when it holds the tombstone of
    /// one the person deleted.
    ///
    /// - Throws: ``MigraineLogError/wrongDataKey`` when it was sealed under another key, or
    ///   ``MigraineLogError/damagedEntry`` when it was changed after it was sealed.
    func entry(openedWith dataKey: DataKey) throws(MigraineLogError) -> MigraineEntry? {
        try opened(with: dataKey).entry
    }

    /// What this record holds, opened with `dataKey`: the entry or its tombstone, and the version
    /// the last writer wins by.
    ///
    /// - Throws: ``MigraineLogError/wrongDataKey`` when it was sealed under another key, or
    ///   ``MigraineLogError/damagedEntry`` when it was changed after it was sealed.
    func opened(with dataKey: DataKey) throws(MigraineLogError) -> OpenedEntry {
        guard keyIdentifier == dataKey.identifier else { throw .wrongDataKey }
        let message: Data
        do {
            message = try dataKey.open(sealed, authenticating: Self.authenticatedData(hour: hour))
        } catch {
            throw .damagedEntry
        }
        let plaintext = try Plaintext(message)
        return OpenedEntry(
            id: plaintext.id,
            entry: plaintext.deleted ? nil : MigraineEntry(plaintext),
            version: EntryVersion(modified: plaintext.modified, isDeleted: plaintext.deleted, plaintext: message)
        )
    }

    // In place rather than as a new record in this one's stead, so the record keeps its name on
    // every device, which take the hour with the record when this version wins there.
    /// Seals `entry`, changed at `modified`, in place of what this record holds, under `dataKey`,
    /// filed in the hour `entry` started in; the record is then not synced.
    ///
    /// - Parameters:
    ///   - entry: The entry to keep in this record.
    ///   - modified: When the person changed it.
    ///   - dataKey: The key the record was opened with.
    /// - Throws: ``MigraineLogError/cannotSave`` when it can't be sealed; the record is then as it
    ///   was.
    func reseal(_ entry: MigraineEntry, modified: Date, with dataKey: DataKey) throws(MigraineLogError) {
        try reseal(Plaintext(entry, modified: modified), filedIn: Self.hour(of: entry.start), with: dataKey)
    }

    // Padded to an entry's length, so a tombstone's ciphertext can't be told from an entry's. The
    // start stays, as the hour it is filed in does.
    /// Seals the tombstone of `entry`, deleted at `modified`, in place of what this record holds,
    /// under `dataKey`; the record is then not synced.
    ///
    /// - Throws: ``MigraineLogError/cannotSave`` when it can't be sealed; the record is then as it
    ///   was.
    func resealAsDeleted(_ entry: MigraineEntry, modified: Date, with dataKey: DataKey) throws(MigraineLogError) {
        try reseal(Plaintext(deleting: entry, modified: modified), filedIn: hour, with: dataKey)
    }

    /// Seals `plaintext` in place of what this record holds, filed in `newHour`, not synced.
    private func reseal(_ plaintext: Plaintext, filedIn newHour: Int, with dataKey: DataKey) throws(MigraineLogError) {
        do {
            sealed = try dataKey.seal(plaintext.bytes, authenticating: Self.authenticatedData(hour: newHour))
        } catch {
            throw .cannotSave
        }
        hour = newHour
        synced = false
    }

    /// The record as it travels to the person's other devices.
    var record: MigraineLogRecord {
        MigraineLogRecord(name: syncName, hour: hour, keyIdentifier: keyIdentifier, sealed: sealed)
    }

    // Clamped rather than trapping: a time a Double holds but an Int of hours can't is filed at the
    // end of the range it is past, and a time that isn't a number in the first hour.
    /// The hour `date` falls in, counted from 1970, rounded down.
    static func hour(of date: Date) -> Int {
        let hours = (date.timeIntervalSince1970 / 3_600).rounded(.down)
        if hours.isNaN { return 0 }
        if hours >= Double(Int.max) { return .max }
        if hours <= Double(Int.min) { return .min }
        return Int(hours)
    }
}

extension SealedMigraineEntry {
    // Big-endian fields at fixed offsets, the same for every entry:
    // layout (1) | identifier (16) | start (8) | has end (1) | end (8) | severity (1)
    //   | kind (1) | joint location (1) | name's length (1) | name (64)
    //   | triggers (1) | other trigger's length (1) | other trigger (64)
    //   | modified (8) | deleted (1).
    // An entry with no end keeps zeros where the end goes; severity 0 is none, joint location 0 is
    // none or not joint pain, and a kind without a name keeps length 0 and zeros where it goes, so the
    // name's slot, padded with zeros, never tells its length. The triggers are a bit each
    // (SealedMigraineEntry+Triggers.swift), and the other trigger's name is kept as the kind's is.
    // "Modified" is when the person last changed the entry, in seconds since 2001, which the last
    // writer wins by on the person's other devices; "deleted" is 1 for the tombstone of an entry
    // they deleted, which keeps the identifier, the start and the time, and zeros everything else.
    // Layout 1, from before entries had a kind, ends after the severity, and reads as a migraine;
    // layout 2, from before entries had triggers, ends after the kind's name, and reads with none;
    // layout 3, from before entries were synced, ends after the triggers, and reads as changed
    // before any entry of a later layout.
    // A layout, kind, location or trigger code this version doesn't know, or bytes that don't hold a
    // name, is a damaged entry: only a later version writes a code this one doesn't know, and that
    // version writes a later layout, which this one reads as damaged too, and which the sync keeps
    // apart, unread (MigraineLogRecord.layout).
    /// The entry as it is sealed.
    fileprivate struct Plaintext {
        /// The layout this version writes, the first byte.
        static let layout = UInt8(MigraineLogRecord.layout)
        /// The bytes every entry's plaintext takes.
        static let byteCount = 177
        /// The layout entries were sealed in before they had a kind.
        static let layoutWithoutKind: UInt8 = 1
        /// The bytes an entry sealed in ``layoutWithoutKind`` takes.
        static let byteCountWithoutKind = 35
        /// The layout entries were sealed in before they had triggers.
        static let layoutWithoutTriggers = UInt8(2)
        /// The bytes an entry sealed in ``layoutWithoutTriggers`` takes.
        static let byteCountWithoutTriggers = 102
        /// The layout entries were sealed in before they were synced.
        static let layoutWithoutVersion = UInt8(3)
        /// The bytes an entry sealed in ``layoutWithoutVersion`` takes.
        static let byteCountWithoutVersion = 168

        /// The entry's identifier.
        var id: UUID
        /// When the pain started, in seconds since 2001, as `Date` keeps it.
        var start: Double
        /// When the pain ended, in seconds since 2001, or nil while it hasn't.
        var end: Double?
        /// How bad it was, as ``MigraineEntry/Severity/code``; 0 for none.
        var severity: UInt8
        /// What kind of pain it was.
        var kind: PainKind
        /// What came before it.
        var triggers: Triggers
        /// When the person last changed it, in seconds since 2001, or nil for an entry sealed
        /// before entries were synced.
        var modified: Double?
        /// Whether this is the tombstone of an entry the person deleted.
        var deleted: Bool

        /// What `entry` holds, changed at `modified`.
        init(_ entry: MigraineEntry, modified: Date) {
            id = entry.id
            start = entry.start.timeIntervalSinceReferenceDate
            end = entry.end?.timeIntervalSinceReferenceDate
            severity = entry.severity?.code ?? 0
            kind = entry.kind
            triggers = entry.triggers
            self.modified = modified.timeIntervalSinceReferenceDate
            deleted = false
        }

        /// The tombstone of `entry`, deleted at `modified`: its identifier and start alone.
        init(deleting entry: MigraineEntry, modified: Date) {
            id = entry.id
            start = entry.start.timeIntervalSinceReferenceDate
            end = nil
            severity = 0
            kind = .migraine
            triggers = Triggers()
            self.modified = modified.timeIntervalSinceReferenceDate
            deleted = true
        }

        /// The plaintext `bytes` lay out, in this layout or one before it.
        ///
        /// - Throws: ``MigraineLogError/damagedEntry`` when they aren't laid out as ``bytes`` lays a
        ///   plaintext out, or as layout 3, 2 or 1 did.
        init(_ bytes: Data) throws(MigraineLogError) {
            let bytes = [UInt8](bytes)
            modified = nil
            deleted = false
            switch (bytes.first ?? 0, bytes.count) {
            case (Self.layout, Self.byteCount):
                guard bytes[176] <= 1 else { throw .damagedEntry }
                modified = Double(bigEndian: bytes[168 ..< 176])
                deleted = bytes[176] == 1
                // A tombstone's kind and triggers are zeros, which name none.
                kind = deleted ? .migraine : try PainKind(code: bytes[35], location: bytes[36], name: bytes[37 ..< 102])
                triggers = deleted ? Triggers() : try Triggers(code: bytes[102], name: bytes[103 ..< 168])
            case (Self.layoutWithoutVersion, Self.byteCountWithoutVersion), (Self.layoutWithoutTriggers, Self.byteCountWithoutTriggers):
                kind = try PainKind(code: bytes[35], location: bytes[36], name: bytes[37 ..< 102])
                triggers = try bytes.count == Self.byteCountWithoutVersion ? Triggers(code: bytes[102], name: bytes[103 ..< 168]) : Triggers()
            case (Self.layoutWithoutKind, Self.byteCountWithoutKind):
                kind = .migraine
                triggers = Triggers()
            default:
                throw .damagedEntry
            }
            guard bytes[25] <= 1 else { throw .damagedEntry }
            id = UUID(uuid: (
                bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7], bytes[8],
                bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15], bytes[16]
            ))
            start = Double(bigEndian: bytes[17 ..< 25])
            end = bytes[25] == 1 ? Double(bigEndian: bytes[26 ..< 34]) : nil
            severity = bytes[34]
        }

        /// The layout, then each field in turn.
        var bytes: Data {
            // In typed parts, so the chain of fields stays quick to type-check.
            let header: Data = Data([Self.layout]) + withUnsafeBytes(of: id.uuid) { Data($0) } + start.bigEndianBytes
            let ending: Data = Data([end == nil ? 0 : 1]) + (end ?? 0).bigEndianBytes
            let kindBytes: Data = deleted ? Data(count: PainKind.sealedByteCount) : kind.bytes
            let triggerBytes: Data = deleted ? Data(count: Triggers.sealedByteCount) : triggers.sealedBytes
            let version: Data = (modified ?? 0).bigEndianBytes + Data([deleted ? 1 : 0])
            return header + ending + Data([severity]) + kindBytes + triggerBytes + version
        }
    }

    /// What an entry filed in `hour` is sealed bound to: the label's length, the label, then the
    /// hour.
    fileprivate static func authenticatedData(hour: Int) -> Data {
        // The label is a constant of 19 bytes, so its count always fits in one.
        Data([UInt8(Data.authenticationLabel.count)]) + Data.authenticationLabel + Int64(hour).bigEndianBytes
    }
}

extension Data {
    /// What names a sealed entry's authenticated data as a migraine entry's.
    fileprivate static let authenticationLabel = Data("SealedMigraineEntry".utf8)
}

extension PainKind {
    /// The bytes a kind takes in a sealed entry: its code, the joint location's, the name's length
    /// and the name's slot.
    fileprivate static let sealedByteCount = 3 + PainName.maximumByteCount
}

extension Triggers {
    /// The bytes the triggers take in a sealed entry: their bits, the other's name's length and its
    /// slot.
    fileprivate static let sealedByteCount = 2 + TriggerName.maximumByteCount
}

extension MigraineEntry {
    /// The entry `plaintext` holds.
    fileprivate init(_ plaintext: SealedMigraineEntry.Plaintext) {
        self.init(
            id: plaintext.id,
            start: Date(timeIntervalSinceReferenceDate: plaintext.start),
            end: plaintext.end.map(Date.init(timeIntervalSinceReferenceDate:)),
            severity: Severity(code: plaintext.severity),
            kind: plaintext.kind,
            triggers: plaintext.triggers,
            changedAt: plaintext.modified.map(Date.init(timeIntervalSinceReferenceDate:))
        )
    }
}

extension MigraineEntry.Severity {
    // A byte per severity, never reused, with 0 for none.
    /// The byte a sealed entry names this severity by.
    fileprivate var code: UInt8 {
        switch self {
        case .mild: 1
        case .moderate: 2
        case .severe: 3
        }
    }

    // Nil for 0, and for a code this version doesn't know, such as one a later version synced in:
    // the migraine is kept without its severity rather than left out of the log.
    /// The severity `code` names, or nil when it names none this version knows.
    fileprivate init?(code: UInt8) {
        switch code {
        case 1: self = .mild
        case 2: self = .moderate
        case 3: self = .severe
        default: return nil
        }
    }
}

extension Double {
    /// The double's bits, most significant byte first.
    fileprivate var bigEndianBytes: Data {
        bitPattern.bigEndianBytes
    }

    /// The double whose bits `bytes` hold, most significant byte first.
    ///
    /// - Parameter bytes: Eight bytes.
    fileprivate init(bigEndian bytes: ArraySlice<UInt8>) {
        self.init(bitPattern: bytes.reduce(0) { $0 << 8 | UInt64($1) })
    }
}

extension FixedWidthInteger {
    /// The integer's bytes, most significant first.
    fileprivate var bigEndianBytes: Data {
        withUnsafeBytes(of: bigEndian) { Data($0) }
    }
}
