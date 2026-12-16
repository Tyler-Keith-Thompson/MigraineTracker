import EnvelopeEncryption
import Foundation
import SwiftData

// Sealed as PressureHistory seals a reading, under the same data key: everything about the entry
// together under AES-256-GCM (its identifier, start, end and severity), and only the hour it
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
// Every entry seals to the same length, ended or not and with a severity or not: the plaintext is
// a fixed binary layout that always holds an end and a severity, behind a flag and a code that say
// whether they are there, so the ciphertext's length tells nothing about the entry.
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
    // layout (1) | identifier (16) | start (8) | has end (1) | end (8) | severity (1).
    // An entry with no end keeps zeros where the end goes; severity 0 is none.
    /// The entry as it is sealed.
    fileprivate struct Plaintext {
        /// The layout this version writes, the first byte.
        static let layout: UInt8 = 1
        /// The bytes every entry's plaintext takes.
        static let byteCount = 35

        /// The entry's identifier.
        var id: UUID
        /// When the migraine started, in seconds since 2001, as `Date` keeps it.
        var start: Double
        /// When the migraine ended, in seconds since 2001, or nil while it hasn't.
        var end: Double?
        /// How bad the migraine was, as ``MigraineEntry/Severity/code``; 0 for none.
        var severity: UInt8

        /// What `entry` holds.
        init(_ entry: MigraineEntry) {
            id = entry.id
            start = entry.start.timeIntervalSinceReferenceDate
            end = entry.end?.timeIntervalSinceReferenceDate
            severity = entry.severity?.code ?? 0
        }

        /// The plaintext `bytes` lay out.
        ///
        /// - Throws: ``MigraineLogError/damagedEntry`` when they aren't laid out as ``bytes`` lays a
        ///   plaintext out.
        init(_ bytes: Data) throws(MigraineLogError) {
            let bytes = [UInt8](bytes)
            guard bytes.count == Self.byteCount, bytes[0] == Self.layout, bytes[25] <= 1 else { throw .damagedEntry }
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
            Data([Self.layout])
                + withUnsafeBytes(of: id.uuid) { Data($0) }
                + start.bigEndianBytes
                + Data([end == nil ? 0 : 1])
                + (end ?? 0).bigEndianBytes
                + Data([severity])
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
            severity: Severity(code: plaintext.severity)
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
