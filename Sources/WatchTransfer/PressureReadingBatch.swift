import BarometerService
import Foundation

// Every reading in one value under one key, 16 bytes each: the pressure in kilopascals, then the
// time in seconds since 2001, each as its Double's bits (Double+Bytes.swift), so the readings that
// arrive equal those sent to the bit and the iPhone can tell one it already holds. Only the
// pressure and the time travel: a batch holds the watch barometer's readings, which carry no
// location, as the watch app asks for none. Its own key, apart from a migraine's and a receipt's, so
// the iPhone tells the kinds of user info apart by it (WatchInbox). Every reading is the iPhone's
// family: the watch's readings join the iPhone's series (MT-48), so of a minute an iPad recorded
// too, the watch's stands, as the iPhone's would.
/// Readings of the watch's barometer as they travel to the iPhone: each one's pressure and time.
public struct PressureReadingBatch: Sendable, Hashable {
    /// The readings, in the order they were taken: each the barometer's, in kilopascals, with no
    /// location, of the iPhone's ``/BarometerService/DeviceFamily``.
    public let readings: [PressureReading]

    /// A batch of `readings`, each kept as what travels of it.
    ///
    /// - Parameter readings: The readings to send. Each is kept as a reading of the barometer, its
    ///   pressure in kilopascals, with no location, of the iPhone's family, as it arrives.
    public init(readings: [PressureReading]) {
        self.readings = readings.map { reading in
            PressureReading(
                pressure: reading.pressure.converted(to: .kilopascals),
                timestamp: reading.timestamp,
                source: .barometer,
                deviceFamily: .iPhone
            )
        }
    }

    /// The batch `userInfo` holds, as ``userInfo`` wrote it.
    ///
    /// Keys other than the batch's are ignored.
    ///
    /// - Parameter userInfo: User info a watch session received.
    /// - Throws: ``MalformedUserInfo`` when `userInfo` holds no batch, or one whose length isn't a
    ///   whole number of readings, or that holds a pressure or a time that isn't finite.
    public init(userInfo: [String: Data]) throws(MalformedUserInfo) {
        guard let data = userInfo[Self.key], data.count.isMultiple(of: Self.readingByteCount) else {
            throw MalformedUserInfo()
        }
        // A stride over the bytes rather than swift-algorithms' `chunks(ofCount:)`: one loop doesn't
        // warrant another package.
        let bytes = Array(data)
        var readings: [PressureReading] = []
        for start in stride(from: 0, to: bytes.count, by: Self.readingByteCount) {
            guard let kilopascals = Double(bigEndianBytes: bytes[start ..< start + 8]),
                  let seconds = Double(bigEndianBytes: bytes[start + 8 ..< start + Self.readingByteCount])
            else { throw MalformedUserInfo() }
            readings.append(PressureReading(
                pressure: Measurement(value: kilopascals, unit: .kilopascals),
                timestamp: Date(timeIntervalSinceReferenceDate: seconds),
                source: .barometer,
                deviceFamily: .iPhone
            ))
        }
        self.readings = readings
    }

    /// The user info that carries this batch to the iPhone.
    public var userInfo: [String: Data] {
        [Self.key: readings.reduce(into: Data()) { bytes, reading in
            bytes.append(reading.pressure.value.bigEndianBytes)
            bytes.append(reading.timestamp.timeIntervalSinceReferenceDate.bigEndianBytes)
        }]
    }

    /// Whether `userInfo` is meant to hold a batch, whether or not it holds one that reads.
    ///
    /// - Parameter userInfo: User info a watch session received.
    /// - Returns: `true` when it has the batch's key.
    package static func isBatch(_ userInfo: [String: Data]) -> Bool {
        userInfo[key] != nil
    }

    /// The key a batch's user info holds its readings under.
    private static let key = "barometerReadings"
    /// The bytes each reading takes.
    private static let readingByteCount = 16
}
