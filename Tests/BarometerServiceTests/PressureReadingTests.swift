import BarometerService
import Foundation
import MigraineTrackerTestSupport
import Testing

@Suite
struct PressureReadingTests {
    @Test func aReadingMadeWithoutALocationHasNone() {
        let expected: Coordinate? = nil

        let sut = PressureReading(
            pressure: Measurement(value: 101.325, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1_700_000_000),
            source: .barometer
        )
        let actual = sut.location

        #expect(actual == expected)
    }

    @Test func aReadingKeepsTheLocationItWasMadeWith() {
        let expected: Coordinate? = Coordinate(latitude: 51.51, longitude: -0.13)

        let sut = PressureReading(
            pressure: Measurement(value: 101.325, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1_700_000_000),
            source: .barometer,
            location: Coordinate(latitude: 51.51, longitude: -0.13)
        )
        let actual = sut.location

        #expect(actual == expected)
    }

    @Test func readingsAtDifferentLocationsDiffer() {
        let here = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer,
            location: Coordinate(latitude: 1, longitude: 2)
        )
        let there = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer,
            location: Coordinate(latitude: 1, longitude: 3)
        )
        let nowhere = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )

        #expect(here != there)
        #expect(here != nowhere)
    }

    @Test(.tags(.conformance))
    func aReadingWithALocationSurvivesEncodingAndDecoding() throws {
        let expected = PressureReading(
            pressure: Measurement(value: 101.325, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1_700_000_000),
            source: .barometer,
            location: Coordinate(latitude: -33.87, longitude: 151.21)
        )

        let data = try JSONEncoder().encode(expected)
        let actual = try JSONDecoder().decode(PressureReading.self, from: data)

        #expect(actual == expected)
    }

    @Test(.tags(.conformance))
    func aReadingWithoutALocationSurvivesEncodingAndDecoding() throws {
        let expected = PressureReading(
            pressure: Measurement(value: 101.325, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1_700_000_000),
            source: .barometer
        )

        let data = try JSONEncoder().encode(expected)
        let actual = try JSONDecoder().decode(PressureReading.self, from: data)

        #expect(actual == expected)
    }

    @Test(.tags(.conformance))
    func aReadingEncodedWithNoLocationKeyDecodesWithNoLocation() throws {
        // A reading as encoded before readings carried a location: no `location` key at all.
        let reading = PressureReading(
            pressure: Measurement(value: 101.325, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1_700_000_000),
            source: .barometer
        )
        var object = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(reading)) as? [String: Any])
        object["location"] = nil
        let data = try JSONSerialization.data(withJSONObject: object)
        let expected: Coordinate? = nil

        let actual = try JSONDecoder().decode(PressureReading.self, from: data).location

        #expect(actual == expected)
    }
}
