import BarometerService
import Foundation
import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing

// Each barometer reading carries the family of the device it was taken on, the iPhone's when none
// is given, and of an iPhone's and an iPad's readings of one minute, the iPhone's supersedes the
// iPad's. 1_797_206_400 is 2026-12-13T00:00:00Z, the start of a minute.
@Suite(.timeLimit(.minutes(1)))
struct PressureReadingDeviceFamilyTests {
    @Test(arguments: [
        (PressureSource.barometer, DeviceFamily?.none, DeviceFamily?.some(.iPhone)),
        (.barometer, .iPhone, .iPhone),
        (.barometer, .iPad, .iPad),
        (.weather, nil, nil),
        (.weather, .iPad, nil),
        (.forecast, .iPhone, nil)
    ])
    func aBarometerReadingHasAFamilyTheIPhonesUnlessGivenAndNoOtherReadingHasOne(
        source: PressureSource,
        given: DeviceFamily?,
        expected: DeviceFamily?
    ) {
        let sut = PressureReading(
            pressure: Measurement(value: 1_013.2, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_206_400),
            source: source,
            deviceFamily: given
        )

        let actual = sut.deviceFamily

        #expect(actual == expected)
    }

    // 00:00:00 to 00:00:59.999 is one minute; 00:01:00 the next, and 23:59:59 the minute before.
    @Test(arguments: [
        (1_797_206_400.0, 1_797_206_400.0, true),
        (1_797_206_400, 1_797_206_459.999, true),
        (1_797_206_459.999, 1_797_206_400, true),
        (1_797_206_400, 1_797_206_460, false),
        (1_797_206_399, 1_797_206_400, false)
    ])
    func theIPhonesReadingSupersedesTheIPadsOnlyInTheSameMinute(iPhoneAt: TimeInterval, iPadAt: TimeInterval, expected: Bool) {
        let iPhone = PressureReading(
            pressure: Measurement(value: 1_013.2, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: iPhoneAt),
            source: .barometer,
            deviceFamily: .iPhone
        )
        let iPad = PressureReading(
            pressure: Measurement(value: 1_000, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: iPadAt),
            source: .barometer,
            deviceFamily: .iPad
        )

        let actual = iPhone.supersedes(iPad)

        #expect(actual == expected)
    }

    @Test(arguments: [
        (DeviceFamily.iPad, DeviceFamily.iPhone),
        (.iPad, .iPad),
        (.iPhone, .iPhone)
    ])
    func noOtherPairOfFamiliesSupersedesInTheSameMinute(newer: DeviceFamily, older: DeviceFamily) {
        let sut = PressureReading(
            pressure: Measurement(value: 1_000, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_206_430),
            source: .barometer,
            deviceFamily: newer
        )
        let other = PressureReading(
            pressure: Measurement(value: 1_013.2, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_206_400),
            source: .barometer,
            deviceFamily: older
        )

        let actual = sut.supersedes(other)

        #expect(actual == false)
    }

    // A weather reading's moment stays its exact time: two settled readings a second apart in one
    // minute, with different retrievals, both stand.
    @Test func weatherReadingsOfOneMinuteAtDifferentTimesNeverSupersede() {
        let earlier = PressureReading(
            pressure: Measurement(value: 1_013.2, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_206_400),
            source: .weather,
            retrievedAt: Date(timeIntervalSince1970: 1_797_210_000)
        )
        let later = PressureReading(
            pressure: Measurement(value: 1_013.2, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_206_401),
            source: .weather,
            retrievedAt: Date(timeIntervalSince1970: 1_797_213_600)
        )
        let expected = [earlier, later]

        let actual = [earlier, later].removingSuperseded()

        #expect(actual == expected)
    }

    // A minute both recorded keeps the iPhone's; the minute after, only the iPad recorded, keeps the
    // iPad's; two iPhone readings of one minute both stay.
    @Test func ofAMinuteBothRecordedTheIPhonesStaysAndAMinuteOnlyTheIPadRecordedKeepsTheIPads() {
        func reading(_ seconds: TimeInterval, _ hectopascals: Double, _ family: DeviceFamily) -> PressureReading {
            PressureReading(
                pressure: Measurement(value: hectopascals, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_206_400 + seconds),
                source: .barometer,
                deviceFamily: family
            )
        }
        let readings = [
            reading(10, 1_000, .iPad),
            reading(20, 1_013, .iPhone),
            reading(40, 1_013.1, .iPhone),
            reading(70, 1_000.1, .iPad)
        ]
        let expected = [readings[1], readings[2], readings[3]]

        let actual = readings.removingSuperseded()

        #expect(actual == expected)
    }

    @Test(.tags(.conformance))
    func aReadingsFamilySurvivesEncodingAndDecoding() throws {
        let expected = PressureReading(
            pressure: Measurement(value: 101.3, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_206_400),
            source: .barometer,
            deviceFamily: .iPad
        )

        let data = try JSONEncoder().encode(expected)
        let actual = try JSONDecoder().decode(PressureReading.self, from: data)

        #expect(actual == expected)
    }

    // As encoded before readings carried a family: no `deviceFamily` key at all.
    @Test(.tags(.conformance))
    func aBarometerReadingEncodedWithoutAFamilyDecodesAsTheIPhones() throws {
        let original = PressureReading(
            pressure: Measurement(value: 101.3, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_206_400),
            source: .barometer,
            deviceFamily: .iPad
        )
        var object = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(original)) as? [String: Any])
        object["deviceFamily"] = nil
        let data = try JSONSerialization.data(withJSONObject: object)
        let expected = DeviceFamily.iPhone

        let actual = try JSONDecoder().decode(PressureReading.self, from: data).deviceFamily

        #expect(actual == expected)
    }

    // A weather reading with a family's key, which no version writes, decodes with none.
    @Test(.tags(.conformance))
    func aWeatherReadingDecodesWithNoFamilyWhateverItsKeySays() throws {
        let original = PressureReading(
            pressure: Measurement(value: 101.3, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_206_400),
            source: .weather
        )
        var object = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(original)) as? [String: Any])
        object["deviceFamily"] = "iPad"
        let data = try JSONSerialization.data(withJSONObject: object)

        let actual = try JSONDecoder().decode(PressureReading.self, from: data).deviceFamily

        #expect(actual == nil)
    }

    // A naive reference for the barometer: a reading goes only when it is the iPad's and an iPhone
    // reading shares its minute, counted by integer division of whole seconds. The readings fall on
    // whole seconds over five minutes, every other one a weather reading at a minute's start, which
    // the rule leaves alone.
    @Test("Of each minute, the iPad's readings go only where the iPhone's are", .tags(.randomized))
    func removingSupersededMatchesTheNaiveFamilyReference() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let count = generator.integer(in: 0 ... 16)
            let readings = (0 ..< count).map { _ in
                let second = generator.integer(in: 0 ... 299)
                guard generator.bernoulli(0.8) else {
                    return PressureReading(
                        pressure: Measurement(value: generator.uniform(in: 990 ..< 1_030), unit: .hectopascals),
                        timestamp: Date(timeIntervalSince1970: 1_797_206_400 + TimeInterval(second / 60 * 60)),
                        source: .weather
                    )
                }
                return PressureReading(
                    pressure: Measurement(value: generator.uniform(in: 990 ..< 1_030), unit: .hectopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_206_400 + TimeInterval(second)),
                    source: .barometer,
                    deviceFamily: generator.bernoulli(0.5) ? .iPhone : .iPad
                )
            }
            func minute(_ reading: PressureReading) -> Int {
                Int(reading.timestamp.timeIntervalSince1970) / 60
            }
            let iPhoneMinutes = Set(readings.filter { $0.deviceFamily == .iPhone }.map(minute))
            let expected = readings.filter { $0.deviceFamily != .iPad || !iPhoneMinutes.contains(minute($0)) }

            let actual = readings.removingSuperseded()

            #expect(actual == expected, "seed \(seed)")
        }
    }
}
