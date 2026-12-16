import BarometerService
import EnvelopeEncryption
import Foundation
import SwiftData

// Everything about the reading is sealed together, the exact time included, under AES-256-GCM:
// the pressure, the time, the source and the location. Only the hour stays in the clear, so a
// range query is a predicate on an index rather than a decrypt of the whole history; the readings
// of the hours at the range's ends are opened and filtered by their exact time. What the hour gives
// away is when the app was recording, to the hour, and nothing it recorded. Rejected: sealing the
// time too and filtering after opening every reading, which makes each query read and decrypt the
// whole history (years of readings, D10), and a clear exact time, which says to the second when
// the person had the app open.
// One sealed message per reading rather than one per field: fields can't be swapped between
// readings, and one nonce and tag per reading instead of five.
// The hour and a label are the authenticated data, so a sealed reading moved to another hour, or
// another record sealed under the same key (a migraine, MT-5) passed off as a reading, won't open.
// The label goes first with its length before it, so no other label and hour make the same bytes.
// Every reading seals to the same length, with a location or without: the plaintext is a fixed
// binary layout that always holds both coordinates, behind a flag that says whether they are
// there, so the ciphertext's length tells nothing about the reading.
// The history will sync through the CloudKit private database (MT-20), which SwiftData supports
// only for models with no unique attributes, no required relationships, and a default or an
// optional for every property; this one has a default for each and no relationships.
/// One reading as the store keeps it: sealed under the data key, filed by the hour it was taken in.
@Model
final class SealedPressureReading {
    #Index<SealedPressureReading>([\.hour])

    /// The hours from 1970 to when the reading was taken, rounded down.
    var hour: Int = 0
    /// The ``/EnvelopeEncryption/DataKey/identifier`` of the key the reading is sealed under.
    var keyIdentifier = Data()
    /// The reading, sealed.
    var sealed = Data()

    /// `reading` sealed under `dataKey`.
    ///
    /// - Throws: ``PressureHistoryError/cannotSave`` when it can't be sealed.
    init(_ reading: PressureReading, sealedWith dataKey: DataKey) throws(PressureHistoryError) {
        let hour = Self.hour(of: reading.timestamp)
        do {
            sealed = try dataKey.seal(Plaintext(reading).bytes, authenticating: Self.authenticatedData(hour: hour))
        } catch {
            throw .cannotSave
        }
        self.hour = hour
        keyIdentifier = dataKey.identifier
    }

    /// The reading this record holds, opened with `dataKey`, or nil when its source isn't one this
    /// version knows.
    ///
    /// - Throws: ``SealedRecordError/wrongDataKey`` when it was sealed under another key, or
    ///   ``SealedRecordError/damaged`` when it was changed after it was sealed.
    func reading(openedWith dataKey: DataKey) throws(SealedRecordError) -> PressureReading? {
        guard keyIdentifier == dataKey.identifier else { throw .wrongDataKey }
        let message: Data
        do {
            message = try dataKey.open(sealed, authenticating: Self.authenticatedData(hour: hour))
        } catch {
            throw .damaged
        }
        return PressureReading(try Plaintext(message))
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

extension SealedPressureReading {
    // Big-endian fields at fixed offsets, the same for every reading:
    // layout (1) | kilopascals (8) | timestamp (8) | source (1) | has location (1) | latitude (8) |
    // longitude (8). A reading with no location keeps zeros where the coordinates go.
    /// The reading as it is sealed.
    fileprivate struct Plaintext {
        /// The layout this version writes, the first byte.
        static let layout: UInt8 = 1
        /// The bytes every reading's plaintext takes.
        static let byteCount = 35

        /// The air pressure, in kilopascals.
        var kilopascals: Double
        /// When the pressure was measured, in seconds since 2001, as `Date` keeps it.
        var timestamp: Double
        /// Where the measurement came from, as ``PressureSource/code``, which may name a source this
        /// version doesn't know.
        var source: UInt8
        /// Roughly where the person was, or nil when the reading has no location.
        var location: Coordinate?

        /// What `reading` holds.
        init(_ reading: PressureReading) {
            kilopascals = reading.pressure.converted(to: .kilopascals).value
            timestamp = reading.timestamp.timeIntervalSinceReferenceDate
            source = reading.source.code
            location = reading.location
        }

        /// The plaintext `bytes` lay out.
        ///
        /// - Throws: ``SealedRecordError/damaged`` when they aren't laid out as ``bytes`` lays a
        ///   plaintext out.
        init(_ bytes: Data) throws(SealedRecordError) {
            let bytes = [UInt8](bytes)
            guard bytes.count == Self.byteCount, bytes[0] == Self.layout, bytes[18] <= 1 else { throw .damaged }
            kilopascals = Double(bigEndian: bytes[1 ..< 9])
            timestamp = Double(bigEndian: bytes[9 ..< 17])
            source = bytes[17]
            location = bytes[18] == 1
                ? Coordinate(latitude: Double(bigEndian: bytes[19 ..< 27]), longitude: Double(bigEndian: bytes[27 ..< 35]))
                : nil
        }

        /// The layout, then each field in turn.
        var bytes: Data {
            Data([Self.layout])
                + kilopascals.bigEndianBytes
                + timestamp.bigEndianBytes
                + Data([source, location == nil ? 0 : 1])
                + (location?.latitude ?? 0).bigEndianBytes
                + (location?.longitude ?? 0).bigEndianBytes
        }
    }

    /// What a reading filed in `hour` is sealed bound to: the label's length, the label, then the
    /// hour.
    fileprivate static func authenticatedData(hour: Int) -> Data {
        // The label is a constant of 21 bytes, so its count always fits in one.
        Data([UInt8(Data.authenticationLabel.count)]) + Data.authenticationLabel + Int64(hour).bigEndianBytes
    }
}

extension Data {
    /// What names a sealed reading's authenticated data as a pressure reading's.
    fileprivate static let authenticationLabel = Data("SealedPressureReading".utf8)
}

extension PressureReading {
    // Nil for a source this version doesn't know, such as one a later version synced in: the
    // reading is left out rather than failing the whole query.
    /// The reading `plaintext` holds, or nil when its source isn't one this version knows.
    fileprivate init?(_ plaintext: SealedPressureReading.Plaintext) {
        guard let source = PressureSource(code: plaintext.source) else { return nil }
        self.init(
            pressure: Measurement(value: plaintext.kilopascals, unit: UnitPressure.kilopascals),
            timestamp: Date(timeIntervalSinceReferenceDate: plaintext.timestamp),
            source: source,
            location: plaintext.location
        )
    }
}

extension PressureSource {
    // A byte of its own per source rather than the raw value's text, whose length differs from one
    // source to the next. Codes are never reused: a source that goes keeps its code unassigned.
    // Hourly summaries name their source by the same codes.
    /// The byte a sealed reading names this source by.
    var code: UInt8 {
        switch self {
        case .barometer: 1
        case .weather: 2
        }
    }

    /// The source `code` names, or nil when it names none this version knows.
    init?(code: UInt8) {
        switch code {
        case 1: self = .barometer
        case 2: self = .weather
        default: return nil
        }
    }
}

extension Double {
    /// The double's bits, most significant byte first.
    var bigEndianBytes: Data {
        bitPattern.bigEndianBytes
    }

    /// The double whose bits `bytes` hold, most significant byte first.
    ///
    /// - Parameter bytes: Eight bytes.
    init(bigEndian bytes: ArraySlice<UInt8>) {
        self.init(bitPattern: bytes.reduce(0) { $0 << 8 | UInt64($1) })
    }
}

extension FixedWidthInteger {
    /// The integer's bytes, most significant first.
    var bigEndianBytes: Data {
        withUnsafeBytes(of: bigEndian) { Data($0) }
    }
}

/// Why a sealed record didn't open.
enum SealedRecordError: Error, Sendable, Hashable {
    /// It was sealed under another key than the store's: the store holds another key's records,
    /// which no one record's fault explains.
    case wrongDataKey
    /// It was changed after it was sealed, or laid out as no version writes.
    case damaged
}
