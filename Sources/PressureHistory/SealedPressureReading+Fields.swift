import BarometerService
import Foundation

// The plaintext's conditions and air quality, each a flag, the bits of what is there, then each
// value, in a file of their own as the fields with more than one value.
extension SealedPressureReading.Plaintext {
    /// The conditions' flag, which says whether there are any, the bit for each that is there,
    /// then each in turn, zero where one isn't.
    var conditionBytes: Data {
        let values: [Double?] = conditions ?? Array(repeating: nil, count: WeatherConditions.sealedCount)
        let flags = Data([conditions == nil ? 0 : 1, Self.presence(of: values)])
        return values.reduce(flags) { $0 + ($1 ?? 0).bigEndianBytes }
    }

    /// The air quality's flag, which says whether there is any, the two bytes of the bit for
    /// each value that is there, then each value in turn, zero where one isn't.
    var airQualityBytes: Data {
        let values: [Double?] = airQuality ?? Array(repeating: nil, count: AirQuality.sealedCount)
        let flags = Data([airQuality == nil ? 0 : 1]) + Self.widePresence(of: values).bigEndianBytes
        return values.reduce(flags) { $0 + ($1 ?? 0).bigEndianBytes }
    }

    /// The bit for each of `values` that is there, the first one's the most significant.
    static func presence(of values: [Double?]) -> UInt8 {
        values.enumerated().reduce(0) { $1.element == nil ? $0 : $0 | UInt8(0x80) >> $1.offset }
    }

    /// The bit for each of `values` that is there in two bytes, the first one's the most
    /// significant.
    static func widePresence(of values: [Double?]) -> UInt16 {
        values.enumerated().reduce(0) { $1.element == nil ? $0 : $0 | UInt16(0x8000) >> $1.offset }
    }

    /// The air quality `bytes` lay out, from the "has air quality" flag on.
    ///
    /// - Throws: ``SealedRecordError/damaged`` when the flag isn't 0 or 1, a reading with no air
    ///   quality has a value present, or a bit past the last value's is set.
    static func airQuality(_ bytes: ArraySlice<UInt8>) throws(SealedRecordError) -> [Double?]? {
        let flag = bytes[bytes.startIndex]
        let presence = UInt16(bytes[bytes.startIndex + 1]) << 8 | UInt16(bytes[bytes.startIndex + 2])
        let unused = UInt16.max >> AirQuality.sealedCount
        guard flag <= 1, flag == 1 || presence == 0, presence & unused == 0 else { throw .damaged }
        guard flag == 1 else { return nil }
        let values = bytes.startIndex + 3
        return (0 ..< AirQuality.sealedCount).map { (index: Int) -> Double? in
            let isPresent: Bool = presence & (UInt16(0x8000) >> index) != 0
            let start: Int = values + index * 8
            return isPresent ? Double(bigEndian: bytes[start ..< start + 8]) : nil
        }
    }

    /// The conditions `bytes` lay out, from the "has conditions" flag on.
    ///
    /// - Throws: ``SealedRecordError/damaged`` when the flag isn't 0 or 1, or a reading with no
    ///   conditions has one present.
    static func conditions(_ bytes: ArraySlice<UInt8>) throws(SealedRecordError) -> [Double?]? {
        let flag = bytes[bytes.startIndex]
        let presence = bytes[bytes.startIndex + 1]
        guard flag <= 1, flag == 1 || presence == 0 else { throw .damaged }
        guard flag == 1 else { return nil }
        let values = bytes.startIndex + 2
        return (0 ..< WeatherConditions.sealedCount).map { index in
            presence & (UInt8(0x80) >> index) == 0 ? nil : Double(bigEndian: bytes[values + index * 8 ..< values + index * 8 + 8])
        }
    }
}
