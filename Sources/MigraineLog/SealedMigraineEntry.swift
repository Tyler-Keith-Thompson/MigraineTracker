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
// The log will sync through the CloudKit private database (MT-20), which SwiftData supports only
// for models with no unique attributes, no required relationships, and a default or an optional for
// every property; this one has a default for each and no relationships.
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

    /// `entry` sealed under `dataKey`.
    ///
    /// - Throws: ``MigraineLogError/cannotSave`` when it can't be sealed.
    init(_ entry: MigraineEntry, sealedWith dataKey: DataKey) throws(MigraineLogError) {
        let hour = Self.hour(of: entry.start)
        do {
            sealed = try dataKey.seal(Plaintext(entry).bytes, authenticating: Self.authenticatedData(hour: hour))
        } catch {
            throw .cannotSave
        }
        self.hour = hour
        keyIdentifier = dataKey.identifier
    }

    /// The entry this record holds, opened with `dataKey`.
    ///
    /// - Throws: ``MigraineLogError/wrongDataKey`` when it was sealed under another key, or
    ///   ``MigraineLogError/damagedEntry`` when it was changed after it was sealed.
    func entry(openedWith dataKey: DataKey) throws(MigraineLogError) -> MigraineEntry {
        guard keyIdentifier == dataKey.identifier else { throw .wrongDataKey }
        let message: Data
        do {
            message = try dataKey.open(sealed, authenticating: Self.authenticatedData(hour: hour))
        } catch {
            throw .damagedEntry
        }
        return MigraineEntry(try Plaintext(message))
    }

    // In place rather than as a new record in this one's stead, so the record a later sync knows
    // stays the one it knew. Filed in the same hour, as only fields other than the start change.
    /// Seals `entry` in place of what this record holds, under `dataKey`, filed in the same hour.
    ///
    /// - Parameters:
    ///   - entry: The entry to keep in this record, with the start of the one it holds.
    ///   - dataKey: The key the record was opened with.
    /// - Throws: ``MigraineLogError/cannotSave`` when it can't be sealed; the record is then as it
    ///   was.
    func reseal(_ entry: MigraineEntry, with dataKey: DataKey) throws(MigraineLogError) {
        do {
            sealed = try dataKey.seal(Plaintext(entry).bytes, authenticating: Self.authenticatedData(hour: hour))
        } catch {
            throw .cannotSave
        }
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
    //   | triggers (1) | other trigger's length (1) | other trigger (64).
    // An entry with no end keeps zeros where the end goes; severity 0 is none, joint location 0 is
    // none or not joint pain, and a kind without a name keeps length 0 and zeros where it goes, so the
    // name's slot, padded with zeros, never tells its length. The triggers are a bit each
    // (SealedMigraineEntry+Triggers.swift), and the other trigger's name is kept as the kind's is.
    // Layout 1, from before entries had a kind, ends after the severity, and reads as a migraine;
    // layout 2, from before entries had triggers, ends after the kind's name, and reads with none.
    // A layout, kind, location or trigger code this version doesn't know, or bytes that don't hold a
    // name, is a damaged entry: only a later version writes a code this one doesn't know, and that
    // version writes a later layout, which this one reads as damaged too.
    /// The entry as it is sealed.
    fileprivate struct Plaintext {
        /// The layout this version writes, the first byte.
        static let layout: UInt8 = 3
        /// The bytes every entry's plaintext takes.
        static let byteCount = 168
        /// The layout entries were sealed in before they had a kind.
        static let layoutWithoutKind: UInt8 = 1
        /// The bytes an entry sealed in ``layoutWithoutKind`` takes.
        static let byteCountWithoutKind = 35
        /// The layout entries were sealed in before they had triggers.
        static let layoutWithoutTriggers = UInt8(2)
        /// The bytes an entry sealed in ``layoutWithoutTriggers`` takes.
        static let byteCountWithoutTriggers = 102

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

        /// What `entry` holds.
        init(_ entry: MigraineEntry) {
            id = entry.id
            start = entry.start.timeIntervalSinceReferenceDate
            end = entry.end?.timeIntervalSinceReferenceDate
            severity = entry.severity?.code ?? 0
            kind = entry.kind
            triggers = entry.triggers
        }

        /// The plaintext `bytes` lay out, in this layout, the one before triggers or the one before
        /// kinds.
        ///
        /// - Throws: ``MigraineLogError/damagedEntry`` when they aren't laid out as ``bytes`` lays a
        ///   plaintext out, or as layout 2 or layout 1 did.
        init(_ bytes: Data) throws(MigraineLogError) {
            let bytes = [UInt8](bytes)
            switch (bytes.first ?? 0, bytes.count) {
            case (Self.layout, Self.byteCount), (Self.layoutWithoutTriggers, Self.byteCountWithoutTriggers):
                kind = try PainKind(code: bytes[35], location: bytes[36], name: bytes[37 ..< 102])
                triggers = try bytes.count == Self.byteCount ? Triggers(code: bytes[102], name: bytes[103 ..< 168]) : Triggers()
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
            let kindBytes: Data = kind.bytes
            return header + ending + Data([severity]) + kindBytes + triggers.sealedBytes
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

extension MigraineEntry {
    /// The entry `plaintext` holds.
    fileprivate init(_ plaintext: SealedMigraineEntry.Plaintext) {
        self.init(
            id: plaintext.id,
            start: Date(timeIntervalSinceReferenceDate: plaintext.start),
            end: plaintext.end.map(Date.init(timeIntervalSinceReferenceDate:)),
            severity: Severity(code: plaintext.severity),
            kind: plaintext.kind,
            triggers: plaintext.triggers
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

extension PainKind {
    // A byte per kind and per joint location, never reused; the name as its UTF-8 bytes, which
    // PainName holds to the slot's 64.
    /// The kind as a sealed entry lays it out: its code, the joint location's code, the name's
    /// length, and the name padded with zeros to its slot.
    fileprivate var bytes: Data {
        let name = Data(nameBytes)
        return Data([code, location?.code ?? 0, UInt8(name.count)]) + name + Data(count: PainName.maximumByteCount - name.count)
    }

    /// The byte a sealed entry names the kind by.
    private var code: UInt8 {
        switch self {
        case .migraine: 1
        case .headache: 2
        case .jointPain: 3
        case .backPain: 4
        case .other: 5
        }
    }

    /// Where joint pain is, or nil for joint pain anywhere and every other kind.
    private var location: JointLocation? {
        guard case .jointPain(let location) = self else { return nil }
        return location
    }

    /// The name the person gave the kind as UTF-8, or none for a kind with a name of the app's.
    private var nameBytes: String.UTF8View {
        guard case .other(let name) = self else { return "".utf8 }
        return name.description.utf8
    }

    /// The kind a sealed entry's `code`, joint `location` code and `name` slot lay out.
    ///
    /// - Throws: ``MigraineLogError/damagedEntry`` for a code this version doesn't know, a location
    ///   on a kind other than joint pain, or a name slot that doesn't hold a name where one goes,
    ///   holds one where none does, or isn't padded with zeros.
    fileprivate init(code: UInt8, location: UInt8, name slot: ArraySlice<UInt8>) throws(MigraineLogError) {
        let length = Int(slot[slot.startIndex])
        let name = slot.dropFirst().prefix(length)
        guard length <= PainName.maximumByteCount, slot.dropFirst(1 + length).allSatisfy({ $0 == 0 }) else {
            throw .damagedEntry
        }
        guard code == 3 || location == 0, code == 5 || length == 0 else { throw .damagedEntry }
        switch code {
        case 1: self = .migraine
        case 2: self = .headache
        case 3: self = .jointPain(try JointLocation(code: location))
        case 4: self = .backPain
        case 5:
            guard let text = String(bytes: name, encoding: .utf8), let name = try? PainName(text), name.description == text else {
                throw .damagedEntry
            }
            self = .other(name: name)
        default: throw .damagedEntry
        }
    }
}

extension JointLocation {
    /// The byte a sealed entry names the location by; 0 is none.
    fileprivate var code: UInt8 {
        switch self {
        case .hands: 1
        case .knees: 2
        case .hips: 3
        case .back: 4
        case .other: 5
        }
    }

    /// The location `code` names, or nil for 0.
    ///
    /// - Throws: ``MigraineLogError/damagedEntry`` for a code this version doesn't know.
    fileprivate init?(code: UInt8) throws(MigraineLogError) {
        switch code {
        case 0: return nil
        case 1: self = .hands
        case 2: self = .knees
        case 3: self = .hips
        case 4: self = .back
        case 5: self = .other
        default: throw .damagedEntry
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
