import BarometerService
import Foundation
import Testing
@testable import WatchTransfer

// What a batch's user info holds, worked out by hand: under "barometerReadings", 16 bytes a reading,
// the kilopascals and then the seconds since 2001, each the bits of its Double, most significant byte
// first. 1.0 is 3F F0 00 00 00 00 00 00, 2.0 is 40 00 …, 100.0 is 40 59 00 …, -1.0 is BF F0 ….
@Suite
struct PressureReadingBatchTests {
    @Test func aReadingCarriesItsKilopascalsThenItsSeconds() {
        let reading = PressureReading(
            pressure: Measurement(value: 1, unit: .kilopascals),
            timestamp: Date(timeIntervalSinceReferenceDate: 2),
            source: .barometer
        )
        let expected: [String: Data] = [
            "barometerReadings": Data([0x3F, 0xF0, 0, 0, 0, 0, 0, 0, 0x40, 0, 0, 0, 0, 0, 0, 0])
        ]

        let actual = PressureReadingBatch(readings: [reading]).userInfo

        #expect(actual == expected)
    }

    @Test func readingsTravelInTheOrderTheyWereTaken() {
        let readings = [
            PressureReading(
                pressure: Measurement(value: 2, unit: .kilopascals),
                timestamp: Date(timeIntervalSinceReferenceDate: 1),
                source: .barometer
            ),
            PressureReading(
                pressure: Measurement(value: 1, unit: .kilopascals),
                timestamp: Date(timeIntervalSinceReferenceDate: -1),
                source: .barometer
            )
        ]
        let expected: [String: Data] = [
            "barometerReadings": Data([
                0x40, 0, 0, 0, 0, 0, 0, 0, 0x3F, 0xF0, 0, 0, 0, 0, 0, 0,
                0x3F, 0xF0, 0, 0, 0, 0, 0, 0, 0xBF, 0xF0, 0, 0, 0, 0, 0, 0
            ])
        ]

        let actual = PressureReadingBatch(readings: readings).userInfo

        #expect(actual == expected)
    }

    @Test func aPressureInAnotherUnitTravelsInKilopascals() {
        let reading = PressureReading(
            pressure: Measurement(value: 1_000, unit: .hectopascals),
            timestamp: Date(timeIntervalSinceReferenceDate: 1),
            source: .barometer
        )
        let expected: [String: Data] = [
            "barometerReadings": Data([0x40, 0x59, 0, 0, 0, 0, 0, 0, 0x3F, 0xF0, 0, 0, 0, 0, 0, 0])
        ]

        let actual = PressureReadingBatch(readings: [reading]).userInfo

        #expect(actual == expected)
    }

    @Test func aReadingIsKeptAsTheBarometersWithNoLocation() {
        let reading = PressureReading(
            pressure: Measurement(value: 1_000, unit: .hectopascals),
            timestamp: Date(timeIntervalSinceReferenceDate: 1),
            source: .weather,
            location: Coordinate(latitude: 39.7, longitude: -105)
        )
        let expected = [PressureReading(
            pressure: Measurement(value: 100, unit: .kilopascals),
            timestamp: Date(timeIntervalSinceReferenceDate: 1),
            source: .barometer
        )]

        let actual = PressureReadingBatch(readings: [reading]).readings

        #expect(actual == expected)
    }

    // The watch's readings join the iPhone's series, so a batch is the iPhone's family both ways,
    // even a reading given as an iPad's.
    @Test func aBatchsReadingsAreTheIPhonesFamilyBothWays() throws {
        let reading = PressureReading(
            pressure: Measurement(value: 100, unit: .kilopascals),
            timestamp: Date(timeIntervalSinceReferenceDate: 1),
            source: .barometer,
            deviceFamily: .iPad
        )
        let expected: [DeviceFamily?] = [.iPhone]

        let sent = PressureReadingBatch(readings: [reading])
        let actualSent = sent.readings.map(\.deviceFamily)
        let actualReceived = try PressureReadingBatch(userInfo: sent.userInfo).readings.map(\.deviceFamily)

        #expect(actualSent == expected)
        #expect(actualReceived == expected)
    }

    @Test func userInfoLaidOutByHandReadsBackAsItsReadings() throws {
        let userInfo: [String: Data] = [
            "barometerReadings": Data([0x40, 0x59, 0, 0, 0, 0, 0, 0, 0xBF, 0xF0, 0, 0, 0, 0, 0, 0])
        ]
        let expected = [PressureReading(
            pressure: Measurement(value: 100, unit: .kilopascals),
            timestamp: Date(timeIntervalSinceReferenceDate: -1),
            source: .barometer
        )]

        let actual = try PressureReadingBatch(userInfo: userInfo).readings

        #expect(actual == expected)
    }

    @Test func anEmptyBatchTravelsAsNoBytesAndReadsBackEmpty() throws {
        let expectedUserInfo: [String: Data] = ["barometerReadings": Data()]
        let expectedReadings: [PressureReading] = []

        let actualUserInfo = PressureReadingBatch(readings: []).userInfo
        let actualReadings = try PressureReadingBatch(userInfo: actualUserInfo).readings

        #expect(actualUserInfo == expectedUserInfo)
        #expect(actualReadings == expectedReadings)
    }

    @Test func keysOtherThanTheBatchsAreIgnored() throws {
        let userInfo: [String: Data] = [
            "barometerReadings": Data([0x3F, 0xF0, 0, 0, 0, 0, 0, 0, 0x3F, 0xF0, 0, 0, 0, 0, 0, 0]),
            "id": Data([1, 2, 3])
        ]
        let expected = [PressureReading(
            pressure: Measurement(value: 1, unit: .kilopascals),
            timestamp: Date(timeIntervalSinceReferenceDate: 1),
            source: .barometer
        )]

        let actual = try PressureReadingBatch(userInfo: userInfo).readings

        #expect(actual == expected)
    }

    @Test func userInfoWithoutTheBatchsKeyThrowsMalformedUserInfo() {
        let userInfo: [String: Data] = ["readings": Data([0x3F, 0xF0, 0, 0, 0, 0, 0, 0, 0x3F, 0xF0, 0, 0, 0, 0, 0, 0])]

        #expect(throws: MalformedUserInfo()) {
            try PressureReadingBatch(userInfo: userInfo)
        }
    }

    @Test(arguments: [15, 17, 8, 1])
    func bytesThatArentAWholeNumberOfReadingsThrowMalformedUserInfo(count: Int) {
        let userInfo: [String: Data] = ["barometerReadings": Data(repeating: 0x3F, count: count)]

        #expect(throws: MalformedUserInfo()) {
            try PressureReadingBatch(userInfo: userInfo)
        }
    }

    // 7F F8 … is a NaN, 7F F0 … infinity.
    @Test(arguments: [
        Data([0x7F, 0xF8, 0, 0, 0, 0, 0, 0, 0x3F, 0xF0, 0, 0, 0, 0, 0, 0]),
        Data([0x3F, 0xF0, 0, 0, 0, 0, 0, 0, 0x7F, 0xF0, 0, 0, 0, 0, 0, 0]),
        Data([0x3F, 0xF0, 0, 0, 0, 0, 0, 0, 0x3F, 0xF0, 0, 0, 0, 0, 0, 0, 0xFF, 0xF0, 0, 0, 0, 0, 0, 0, 0x3F, 0xF0, 0, 0, 0, 0, 0, 0])
    ])
    func aPressureOrATimeThatIsntFiniteThrowsMalformedUserInfo(bytes: Data) {
        let userInfo: [String: Data] = ["barometerReadings": bytes]

        #expect(throws: MalformedUserInfo()) {
            try PressureReadingBatch(userInfo: userInfo)
        }
    }

    @Test func userInfoWithTheBatchsKeyIsABatchWhetherOrNotItReads() {
        let malformed: [String: Data] = ["barometerReadings": Data([1])]
        let migraine: [String: Data] = [
            "id": Data([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16]),
            "start": Data([0x3F, 0xF0, 0, 0, 0, 0, 0, 0])
        ]

        let actualMalformed = PressureReadingBatch.isBatch(malformed)
        let actualMigraine = PressureReadingBatch.isBatch(migraine)

        #expect(actualMalformed)
        #expect(!actualMigraine)
    }
}
