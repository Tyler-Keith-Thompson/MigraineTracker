import BarometerService
import EnvelopeEncryption
import Foundation
import SwiftData

// Sealed and filed as readings are (SealedPressureReading.swift): everything but the hour sealed
// together under AES-256-GCM, the hour in the clear for range queries, and the hour bound in as
// authenticated data behind a label of its own, so a summary can't be passed off as a reading, nor a
// reading as a summary, nor either moved to another hour. The hour's start is the clear hour, so no
// time is sealed. Every summary seals to the same length, with a location or without. Its sync
// bookkeeping is a reading's (SealedPressureReading.swift).
// An entity of its own rather than a kind of reading: a reading's layout has no room for a minimum,
// a maximum and a count, and a second layout behind the reading's label would let one be read as the
// other. CloudKit's rules hold as for readings: a default for each property, no relationships.
// The device family came with layout 2; a summary sealed in layout 1 opens as the iPhone's, as every
// barometer reading before families was.
/// An hour of the barometer's readings, summed up, as the store keeps it: sealed under the data key,
/// filed by the hour.
@Model
final class SealedHourlyPressure {
    #Index<SealedHourlyPressure>([\.hour])

    /// The hours from 1970 to the hour summed up.
    var hour: Int = 0
    /// The ``/EnvelopeEncryption/DataKey/identifier`` of the key the summary is sealed under.
    var keyIdentifier = Data()
    /// The summary, sealed.
    var sealed = Data()
    /// The record's name on every device that holds it, or empty for a record kept before records
    /// had one.
    var syncName = ""
    /// Whether the person's other devices hold the record.
    var synced = false

    /// `hourly` sealed under `dataKey`, filed in `hour`, the hour `hourly` starts.
    ///
    /// - Throws: ``PressureHistoryError/cannotSave`` when it can't be sealed.
    init(_ hourly: HourlyPressure, filedIn hour: Int, sealedWith dataKey: DataKey) throws(PressureHistoryError) {
        do {
            sealed = try dataKey.seal(Plaintext(hourly).bytes, authenticating: Self.authenticatedData(hour: hour))
        } catch {
            throw .cannotSave
        }
        self.hour = hour
        keyIdentifier = dataKey.identifier
        syncName = UUID().uuidString
    }

    /// The record another of the person's devices sent, kept as it came and synced.
    init(_ record: PressureHistoryRecord) {
        hour = record.hour
        keyIdentifier = record.keyIdentifier
        sealed = record.sealed
        syncName = record.name
        synced = true
    }

    /// The summary this record holds, opened with `dataKey`, or nil when its source or its device
    /// family isn't one this version knows; one sealed in layout 1 as the iPhone's.
    ///
    /// - Throws: ``SealedRecordError/wrongDataKey`` when it was sealed under another key, or
    ///   ``SealedRecordError/damaged`` when it was changed after it was sealed.
    func hourly(openedWith dataKey: DataKey) throws(SealedRecordError) -> HourlyPressure? {
        try Self.hourly(sealed: sealed, hour: hour, keyIdentifier: keyIdentifier, key: dataKey)
    }

    /// The summary `record` holds, opened with `dataKey`, as ``hourly(openedWith:)`` opens one kept.
    ///
    /// - Throws: ``SealedRecordError/wrongDataKey`` when it was sealed under another key, or
    ///   ``SealedRecordError/damaged`` when it was changed after it was sealed.
    static func hourly(in record: PressureHistoryRecord, openedWith dataKey: DataKey) throws(SealedRecordError) -> HourlyPressure? {
        try hourly(sealed: record.sealed, hour: record.hour, keyIdentifier: record.keyIdentifier, key: dataKey)
    }

    private static func hourly(sealed: Data, hour: Int, keyIdentifier: Data, key dataKey: DataKey) throws(SealedRecordError) -> HourlyPressure? {
        guard keyIdentifier == dataKey.identifier else { throw .wrongDataKey }
        let message: Data
        do {
            message = try dataKey.open(sealed, authenticating: authenticatedData(hour: hour))
        } catch {
            throw .damaged
        }
        return HourlyPressure(try Plaintext(message), start: Date(timeIntervalSince1970: Double(hour) * 3_600))
    }
}

extension SealedHourlyPressure {
    // Big-endian fields at fixed offsets, the same for every summary:
    // layout (1) | mean (8) | minimum (8) | maximum (8) | count (8) | source (1) | has location (1) |
    // latitude (8) | longitude (8) | device family (1). Pressures in kilopascals, the family
    // DeviceFamily.code. Layout 1, which came before the family, ends after the longitude.
    /// The summary as it is sealed.
    fileprivate struct Plaintext {
        /// The layout this version writes, the first byte.
        static let layout = UInt8(PressureHistoryRecord.Kind.hourly.layout)
        /// The bytes every summary's plaintext takes.
        static let byteCount = 52
        /// The layout summaries were sealed in before they carried a device family.
        static let layoutWithoutFamily: UInt8 = 1
        /// The bytes a plaintext in ``layoutWithoutFamily`` takes.
        static let byteCountWithoutFamily = 51

        var mean: Double
        var minimum: Double
        var maximum: Double
        var count: UInt64
        /// Where the readings came from, as ``PressureSource/code``.
        var source: UInt8
        var location: Coordinate?
        /// The family of the device the readings were taken on, as ``/BarometerService/DeviceFamily/code``,
        /// which may name a family this version doesn't know.
        var deviceFamily: UInt8

        /// What `hourly` holds.
        init(_ hourly: HourlyPressure) {
            mean = hourly.mean.converted(to: .kilopascals).value
            minimum = hourly.minimum.converted(to: .kilopascals).value
            maximum = hourly.maximum.converted(to: .kilopascals).value
            count = UInt64(clamping: hourly.count)
            source = hourly.source.code
            location = hourly.location
            deviceFamily = hourly.deviceFamily.code
        }

        /// The plaintext `bytes` lay out, in this layout or layout 1.
        ///
        /// - Throws: ``SealedRecordError/damaged`` when they aren't laid out as ``bytes`` lays a
        ///   plaintext out, or as layout 1 did.
        init(_ bytes: Data) throws(SealedRecordError) {
            let bytes = [UInt8](bytes)
            let isCurrent = bytes.count == Self.byteCount && bytes.first == Self.layout
            let isWithoutFamily = bytes.count == Self.byteCountWithoutFamily && bytes.first == Self.layoutWithoutFamily
            guard isCurrent || isWithoutFamily, bytes[34] <= 1 else { throw .damaged }
            mean = Double(bigEndian: bytes[1 ..< 9])
            minimum = Double(bigEndian: bytes[9 ..< 17])
            maximum = Double(bigEndian: bytes[17 ..< 25])
            count = bytes[25 ..< 33].reduce(0) { $0 << 8 | UInt64($1) }
            source = bytes[33]
            location = bytes[34] == 1
                ? Coordinate(latitude: Double(bigEndian: bytes[35 ..< 43]), longitude: Double(bigEndian: bytes[43 ..< 51]))
                : nil
            deviceFamily = isCurrent ? bytes[51] : DeviceFamily.iPhone.code
        }

        /// The layout, then each field in turn.
        var bytes: Data {
            Data([Self.layout])
                + mean.bigEndianBytes
                + minimum.bigEndianBytes
                + maximum.bigEndianBytes
                + count.bigEndianBytes
                + Data([source, location == nil ? 0 : 1])
                + (location?.latitude ?? 0).bigEndianBytes
                + (location?.longitude ?? 0).bigEndianBytes
                + Data([deviceFamily])
        }
    }

    /// What a summary filed in `hour` is sealed bound to: the label's length, the label, then the
    /// hour.
    fileprivate static func authenticatedData(hour: Int) -> Data {
        // The label is a constant of 20 bytes, so its count always fits in one.
        Data([UInt8(Data.hourlyAuthenticationLabel.count)]) + Data.hourlyAuthenticationLabel + Int64(hour).bigEndianBytes
    }
}

extension Data {
    /// What names a sealed summary's authenticated data as an hourly summary's.
    fileprivate static let hourlyAuthenticationLabel = Data("SealedHourlyPressure".utf8)
}

extension HourlyPressure {
    // Nil for a source this version doesn't know or the forecast, as for readings; a count past
    // Int's range is clamped, as no hour holds that many.
    /// The summary `plaintext` holds, of the hour starting at `start`, or nil when its source or its
    /// device family isn't one the history keeps.
    fileprivate init?(_ plaintext: SealedHourlyPressure.Plaintext, start: Date) {
        // A summary is always some family's, so none (0) is a family no version writes, and is left
        // out as one this version doesn't know.
        guard let source = PressureSource(code: plaintext.source),
              let family = DeviceFamily?.init(code: plaintext.deviceFamily) ?? nil else { return nil }
        self.init(
            start: start,
            mean: Measurement(value: plaintext.mean, unit: UnitPressure.kilopascals),
            minimum: Measurement(value: plaintext.minimum, unit: UnitPressure.kilopascals),
            maximum: Measurement(value: plaintext.maximum, unit: UnitPressure.kilopascals),
            count: Int(clamping: plaintext.count),
            source: source,
            location: plaintext.location,
            deviceFamily: family
        )
    }
}
