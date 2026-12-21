import BarometerService
import EnvelopeEncryption
import Foundation
import SwiftData

// Everything about the reading is sealed together, the exact time included, under AES-256-GCM:
// the pressure, the time, the source, the location and, for the weather source's, the rest of the
// hour's weather, its air quality, the ground's height and when the app retrieved it. Only the
// hour stays in the clear, so a range query is a predicate on an index rather than a decrypt of the
// whole history; the readings of the hours at the range's ends are opened and filtered by their
// exact time. What the hour gives away is when the app was recording, to the hour, and nothing it recorded. Rejected: sealing the
// time too and filtering after opening every reading, which makes each query read and decrypt the
// whole history (years of readings, D10), and a clear exact time, which says to the second when
// the person had the app open.
// One sealed message per reading rather than one per field: fields can't be swapped between
// readings, and one nonce and tag per reading instead of five.
// The hour and a label are the authenticated data, so a sealed reading moved to another hour, or
// another record sealed under the same key (a migraine, MT-5) passed off as a reading, won't open.
// The label goes first with its length before it, so no other label and hour make the same bytes.
// Every reading seals to the same length, with a location or without, from either source: the
// plaintext is a fixed binary layout that always holds both coordinates and every weather
// condition, behind flags that say which are there, so the ciphertext's length tells nothing about
// the reading. That costs the barometer's readings 175 bytes each they don't use, which keeps a
// reading's source out of the clear.
// The weather conditions came with layout 2, the air quality with layout 3, the ground's height
// with layout 4, the time of retrieval with layout 5, the device family with layout 6. Readings
// sealed in layout 1 before the conditions still open, with none of them, those sealed in layout 2
// with their conditions alone, those sealed in layout 3 with no height, those sealed in layout 4
// with no time of retrieval, and those sealed in layout 5 with no family, a barometer reading among
// them the iPhone's (PressureReading's initializer), so a store needs no migration for them: the
// layout byte, sealed with the rest, says which one a reading is in. Rejected: an entity of the conditions' own, or the
// air quality's, beside the reading, which a schema change and a join on every read would need, and
// whose rows would put which hours the weather source filled in the clear.
// A record keeps its sync bookkeeping in the clear beside the sealed reading: a random name, the
// same on every device that holds the record, and whether the person's other devices hold it. Neither
// says anything about the reading. A default for each property and no relationships, so a store from
// before the bookkeeping opens by lightweight migration, each record unnamed and not synced.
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
    /// The record's name on every device that holds it, or empty for a record kept before records
    /// had one, which ``PressureHistoryModelActor/unsyncedRecords(limit:)`` names.
    var syncName = ""
    /// Whether the person's other devices hold the record.
    var synced = false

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

    /// The reading this record holds, opened with `dataKey`, or nil when its source isn't one this
    /// version knows.
    ///
    /// A reading sealed in layout 1 opens with no conditions, no air quality, no height and no time
    /// of retrieval, one sealed in layout 2 with no air quality, no height and no time of retrieval,
    /// one sealed in layout 3 with no height and no time of retrieval, one sealed in layout 4 with no
    /// time of retrieval, and a barometer reading sealed in layout 5 or before as the iPhone's.
    ///
    /// - Throws: ``SealedRecordError/wrongDataKey`` when it was sealed under another key, or
    ///   ``SealedRecordError/damaged`` when it was changed after it was sealed.
    func reading(openedWith dataKey: DataKey) throws(SealedRecordError) -> PressureReading? {
        try Self.reading(sealed: sealed, hour: hour, keyIdentifier: keyIdentifier, key: dataKey)
    }

    /// The reading `record` holds, opened with `dataKey`, as ``reading(openedWith:)`` opens one
    /// kept.
    ///
    /// - Throws: ``SealedRecordError/wrongDataKey`` when it was sealed under another key, or
    ///   ``SealedRecordError/damaged`` when it was changed after it was sealed.
    static func reading(in record: PressureHistoryRecord, openedWith dataKey: DataKey) throws(SealedRecordError) -> PressureReading? {
        try reading(sealed: record.sealed, hour: record.hour, keyIdentifier: record.keyIdentifier, key: dataKey)
    }

    private static func reading(sealed: Data, hour: Int, keyIdentifier: Data, key dataKey: DataKey) throws(SealedRecordError) -> PressureReading? {
        guard keyIdentifier == dataKey.identifier else { throw .wrongDataKey }
        let message: Data
        do {
            message = try dataKey.open(sealed, authenticating: authenticatedData(hour: hour))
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
    // longitude (8) | has conditions (1) | conditions present (1) | temperature (8) |
    // relative humidity (8) | dew point (8) | apparent temperature (8) | wind speed (8) |
    // wind gusts (8) | precipitation (8) | cloud cover (8) | has air quality (1) |
    // air quality present (2) | PM2.5 (8) | PM10 (8) | ozone (8) | nitrogen dioxide (8) | US AQI (8) |
    // alder (8) | birch (8) | grass (8) | mugwort (8) | olive (8) | ragweed pollen (8) |
    // has elevation (1) | elevation (8) | has retrieval time (1) | retrieval time (8) |
    // device family (1).
    // A reading with no location keeps zeros where the coordinates go, one with no conditions, or
    // without one of them, zeros where they go, and one with no air quality, or without one of its
    // values, zeros where those go. "Conditions present" has a bit for each, the first condition's
    // the most significant, and "air quality present" a bit for each value in its two bytes, the
    // first value's the most significant of the first byte, the last five bits zero. Temperatures in
    // degrees Celsius, speeds in kilometers an hour, precipitation in millimeters, humidity and
    // cloud cover in percent, the pollutants in micrograms per cubic meter and the pollen in grains
    // per cubic meter, the elevation in meters, zero when the reading has none, and the retrieval
    // time in seconds since 2001, as `Date` keeps it, zero when the reading has none. The device
    // family is DeviceFamily.code, 0 for a reading with none. Layout 5, which came before the family,
    // ends after the retrieval time, layout 4, which came before the retrieval time, after the
    // elevation, layout 3, which came before
    // the elevation, after the ragweed pollen, layout 2, which came before the air
    // quality, after the cloud cover, and layout 1, which came before the conditions, after the
    // longitude.
    /// The reading as it is sealed.
    struct Plaintext {
        /// The layout this version writes, the first byte.
        static let layout = UInt8(PressureHistoryRecord.Kind.reading.layout)
        /// The bytes every reading's plaintext takes.
        static let byteCount = 211
        /// The layout readings were sealed in before they carried the family of the device they
        /// were taken on.
        static let layoutWithoutFamily: UInt8 = 5
        /// The bytes a plaintext in ``layoutWithoutFamily`` takes.
        static let byteCountWithoutFamily = 210
        /// The layout readings were sealed in before they carried when they were retrieved.
        static let layoutWithoutRetrieval: UInt8 = 4
        /// The bytes a plaintext in ``layoutWithoutRetrieval`` takes.
        static let byteCountWithoutRetrieval = 201
        /// The layout readings were sealed in before they carried the ground's height.
        static let layoutWithoutElevation: UInt8 = 3
        /// The bytes a plaintext in ``layoutWithoutElevation`` takes.
        static let byteCountWithoutElevation = 192
        /// The layout readings were sealed in before they carried air quality.
        static let layoutWithoutAirQuality: UInt8 = 2
        /// The bytes a plaintext in ``layoutWithoutAirQuality`` takes.
        static let byteCountWithoutAirQuality = 101
        /// The layout readings were sealed in before they carried weather conditions.
        static let layoutWithoutConditions: UInt8 = 1
        /// The bytes a plaintext in ``layoutWithoutConditions`` takes.
        static let byteCountWithoutConditions = 35

        /// The air pressure, in kilopascals.
        var kilopascals: Double
        /// When the pressure was measured, in seconds since 2001, as `Date` keeps it.
        var timestamp: Double
        /// Where the measurement came from, as ``PressureSource/code``, which may name a source this
        /// version doesn't know.
        var source: UInt8
        /// Roughly where the person was, or nil when the reading has no location.
        var location: Coordinate?
        /// The rest of the hour's weather, each in the unit the layout keeps it in, or nil when the
        /// reading has none.
        var conditions: [Double?]?
        /// The air at the hour, each value in the unit the layout keeps it in, or nil when the
        /// reading has none.
        var airQuality: [Double?]?
        /// The ground's height, in meters, or nil when the reading has none.
        var elevation: Double?
        /// When the reading was retrieved, in seconds since 2001, as `Date` keeps it, or nil when
        /// the reading has no time of retrieval.
        var retrievedAt: Double?
        /// The family of the device the reading was taken on, as ``/BarometerService/DeviceFamily/code``,
        /// 0 for none, which may name a family this version doesn't know.
        var deviceFamily: UInt8

        /// What `reading` holds.
        init(_ reading: PressureReading) {
            kilopascals = reading.pressure.converted(to: .kilopascals).value
            timestamp = reading.timestamp.timeIntervalSinceReferenceDate
            source = reading.source.code
            location = reading.location
            conditions = reading.conditions?.sealedValues
            airQuality = reading.airQuality?.sealedValues
            elevation = reading.elevation?.converted(to: .meters).value
            retrievedAt = reading.retrievedAt?.timeIntervalSinceReferenceDate
            deviceFamily = reading.deviceFamily?.code ?? 0
        }

        /// The plaintext `bytes` lay out, in this layout or one of the five before it.
        ///
        /// - Throws: ``SealedRecordError/damaged`` when they aren't laid out as ``bytes`` lays a
        ///   plaintext out, or as layout 5, layout 4, layout 3, layout 2 or layout 1 did.
        init(_ bytes: Data) throws(SealedRecordError) {
            let bytes = [UInt8](bytes)
            let isCurrent = bytes.count == Self.byteCount && bytes.first == Self.layout
            let isWithoutFamily = bytes.count == Self.byteCountWithoutFamily && bytes.first == Self.layoutWithoutFamily
            let isWithoutRetrieval = bytes.count == Self.byteCountWithoutRetrieval && bytes.first == Self.layoutWithoutRetrieval
            let isWithoutElevation = bytes.count == Self.byteCountWithoutElevation && bytes.first == Self.layoutWithoutElevation
            let isWithoutAirQuality = bytes.count == Self.byteCountWithoutAirQuality && bytes.first == Self.layoutWithoutAirQuality
            let isWithoutConditions = bytes.count == Self.byteCountWithoutConditions && bytes.first == Self.layoutWithoutConditions
            let isKnown = isCurrent || isWithoutFamily || isWithoutRetrieval || isWithoutElevation || isWithoutAirQuality
                || isWithoutConditions
            guard isKnown, bytes[18] <= 1 else { throw .damaged }
            kilopascals = Double(bigEndian: bytes[1 ..< 9])
            timestamp = Double(bigEndian: bytes[9 ..< 17])
            source = bytes[17]
            location = bytes[18] == 1
                ? Coordinate(latitude: Double(bigEndian: bytes[19 ..< 27]), longitude: Double(bigEndian: bytes[27 ..< 35]))
                : nil
            conditions = try isWithoutConditions ? nil : Self.conditions(bytes[35 ..< 101])
            airQuality = try isCurrent || isWithoutFamily || isWithoutRetrieval || isWithoutElevation
                ? Self.airQuality(bytes[101 ..< 192]) : nil
            elevation = try isCurrent || isWithoutFamily || isWithoutRetrieval ? Self.flaggedValue(bytes[192 ..< 201]) : nil
            retrievedAt = try isCurrent || isWithoutFamily ? Self.flaggedValue(bytes[201 ..< 210]) : nil
            deviceFamily = isCurrent ? bytes[210] : 0
        }

        /// The layout, then each field in turn.
        var bytes: Data {
            // In parts, each typed, so the compiler checks each alone.
            let reading: Data = Data([Self.layout]) + kilopascals.bigEndianBytes + timestamp.bigEndianBytes
            let flags: Data = Data([source, location == nil ? 0 : 1])
            let place: Data = (location?.latitude ?? 0).bigEndianBytes + (location?.longitude ?? 0).bigEndianBytes
            let stamps: Data = Self.flagged(elevation) + Self.flagged(retrievedAt) + Data([deviceFamily])
            return reading + flags + place + conditionBytes + airQualityBytes + stamps
        }

        /// A flag that says whether there is a value, then the value, zero where there is none.
        private static func flagged(_ value: Double?) -> Data {
            Data([value == nil ? 0 : 1]) + (value ?? 0).bigEndianBytes
        }

        /// The value `bytes` lay out, from its flag on: the elevation's or the retrieval time's.
        ///
        /// - Throws: ``SealedRecordError/damaged`` when the flag isn't 0 or 1.
        private static func flaggedValue(_ bytes: ArraySlice<UInt8>) throws(SealedRecordError) -> Double? {
            let flag = bytes[bytes.startIndex]
            guard flag <= 1 else { throw .damaged }
            return flag == 1 ? Double(bigEndian: bytes[(bytes.startIndex + 1)...]) : nil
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
    // Nil for a source this version doesn't know, such as one a later version synced in, or the
    // forecast, which the history never keeps: the reading is left out rather than failing the
    // whole query. A family this version doesn't know is left out the same way.
    /// The reading `plaintext` holds, or nil when its source or its device family isn't one the
    /// history keeps.
    fileprivate init?(_ plaintext: SealedPressureReading.Plaintext) {
        guard let source = PressureSource(code: plaintext.source), let family = DeviceFamily?.init(code: plaintext.deviceFamily) else {
            return nil
        }
        self.init(
            pressure: Measurement(value: plaintext.kilopascals, unit: UnitPressure.kilopascals),
            timestamp: Date(timeIntervalSinceReferenceDate: plaintext.timestamp),
            source: source,
            location: plaintext.location,
            conditions: plaintext.conditions.map(WeatherConditions.init(sealedValues:)),
            airQuality: plaintext.airQuality.map(AirQuality.init(sealedValues:)),
            elevation: plaintext.elevation.map { Measurement(value: $0, unit: UnitLength.meters) },
            retrievedAt: plaintext.retrievedAt.map(Date.init(timeIntervalSinceReferenceDate:)),
            deviceFamily: family
        )
    }
}

extension WeatherConditions {
    // Eight conditions use every bit of the one presence byte, so a ninth needs a new layout (a wider
    // presence field, and the fixed length that follows from it): added here alone, its bit would
    // shift out of the byte and the value would read back as nil, with nothing to say it was lost.
    /// How many values a sealed reading keeps for the conditions.
    static let sealedCount = 8

    // Compaction orders readings by these too, so it compares the conditions in the units they
    // are kept in.
    /// Each condition in the unit a sealed reading keeps it in, in the order the layout keeps them.
    var sealedValues: [Double?] {
        [
            temperature?.converted(to: .celsius).value,
            relativeHumidity,
            dewPoint?.converted(to: .celsius).value,
            apparentTemperature?.converted(to: .celsius).value,
            windSpeed?.converted(to: .kilometersPerHour).value,
            windGusts?.converted(to: .kilometersPerHour).value,
            precipitation?.converted(to: .millimeters).value,
            cloudCover
        ]
    }

    /// The conditions `values` hold, in the order and units ``sealedValues`` gives them.
    ///
    /// - Parameter values: ``sealedCount`` values.
    fileprivate init(sealedValues values: [Double?]) {
        self.init(
            temperature: values[0].map { Measurement(value: $0, unit: .celsius) },
            relativeHumidity: values[1],
            dewPoint: values[2].map { Measurement(value: $0, unit: .celsius) },
            apparentTemperature: values[3].map { Measurement(value: $0, unit: .celsius) },
            windSpeed: values[4].map { Measurement(value: $0, unit: .kilometersPerHour) },
            windGusts: values[5].map { Measurement(value: $0, unit: .kilometersPerHour) },
            precipitation: values[6].map { Measurement(value: $0, unit: .millimeters) },
            cloudCover: values[7]
        )
    }
}

extension AirQuality {
    // Eleven values in the two presence bytes, which have room for five more; another value would
    // still move the elevation's and the retrieval time's bytes after it, so it needs a layout of its own.
    /// How many values a sealed reading keeps for the air quality.
    static let sealedCount = 11

    // Compaction orders readings by these too.
    /// Each value in the unit a sealed reading keeps it in, in the order the layout keeps them.
    var sealedValues: [Double?] {
        [pm25, pm10, ozone, nitrogenDioxide, usAirQualityIndex, alderPollen, birchPollen, grassPollen, mugwortPollen, olivePollen, ragweedPollen]
    }

    /// The air quality `values` hold, in the order ``sealedValues`` gives them.
    ///
    /// - Parameter values: ``sealedCount`` values.
    fileprivate init(sealedValues values: [Double?]) {
        self.init(
            pm25: values[0],
            pm10: values[1],
            ozone: values[2],
            nitrogenDioxide: values[3],
            usAirQualityIndex: values[4],
            alderPollen: values[5],
            birchPollen: values[6],
            grassPollen: values[7],
            mugwortPollen: values[8],
            olivePollen: values[9],
            ragweedPollen: values[10]
        )
    }
}
