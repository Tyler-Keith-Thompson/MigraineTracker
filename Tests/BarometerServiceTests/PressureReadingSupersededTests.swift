import BarometerService
import Foundation
import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing

// Which of a moment's readings counts: the weather source's estimate of an hour in progress is
// provisional, and a settled reading, then a later retrieval, supersedes it. 1_797_206_400 is
// 2026-12-13T00:00:00Z, the start of a GMT hour.
@Suite(.timeLimit(.minutes(1)))
struct PressureReadingSupersededTests {
    @Test(arguments: [
        (Optional<TimeInterval>.none, false),
        (1_797_206_400, true),
        (1_797_208_200, true),
        (1_797_209_999.999, true),
        (1_797_210_000, false),
        (1_797_213_600, false)
    ])
    func aReadingRetrievedBeforeItsHourEndedIsProvisional(retrievedAt: TimeInterval?, expected: Bool) {
        let sut = PressureReading(
            pressure: Measurement(value: 1_013.2, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_206_400),
            source: .weather,
            retrievedAt: retrievedAt.map(Date.init(timeIntervalSince1970:))
        )

        let actual = sut.isProvisional

        #expect(actual == expected)
    }

    @Test(arguments: [1_797_206_400.0, 1_797_207_600, 1_797_209_999.5])
    func theEndOfAReadingsHourIsTheNextWholeGMTHour(timestamp: TimeInterval) {
        let expected = Date(timeIntervalSince1970: 1_797_210_000)
        let sut = PressureReading(
            pressure: Measurement(value: 101.3, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: timestamp),
            source: .weather
        )

        let actual = sut.endOfHour

        #expect(actual == expected)
    }

    // At 15:20, 16:05 and 16:10 for the 15:00 hour, and one with no time of retrieval, which counts
    // as settled and retrieved before any other.
    @Test(arguments: [
        (Optional<TimeInterval>.none, 1_797_207_600.0, true),
        (1_797_207_600.0, Optional<TimeInterval>.none, false),
        (1_797_210_300, 1_797_207_600, true),
        (1_797_207_600, 1_797_210_300, false),
        (1_797_207_900, 1_797_207_600, true),
        (1_797_210_600, 1_797_210_300, true),
        (1_797_210_300, 1_797_210_600, false),
        (1_797_210_300, nil, true),
        (nil, 1_797_210_300, false),
        (nil, nil, false),
        (1_797_210_300, 1_797_210_300, false)
    ])
    func aSettledReadingThenTheLaterRetrievalSupersedes(newer: TimeInterval?, older: TimeInterval?, expected: Bool) {
        func reading(_ retrievedAt: TimeInterval?) -> PressureReading {
            PressureReading(
                pressure: Measurement(value: 1_013.2, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_206_400),
                source: .weather,
                retrievedAt: retrievedAt.map(Date.init(timeIntervalSince1970:))
            )
        }
        let sut = reading(newer)

        let actual = sut.supersedes(reading(older))

        #expect(actual == expected)
    }

    // A provisional reading taken at another moment, or from another source, is never superseded.
    @Test func onlyAReadingOfTheSameSourceAndMomentIsSuperseded() {
        let settled = PressureReading(
            pressure: Measurement(value: 1_013.2, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_206_400),
            source: .weather,
            retrievedAt: Date(timeIntervalSince1970: 1_797_213_600)
        )
        let otherMoment = PressureReading(
            pressure: Measurement(value: 1_013.2, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_210_000),
            source: .weather,
            retrievedAt: Date(timeIntervalSince1970: 1_797_210_600)
        )
        let otherSource = PressureReading(
            pressure: Measurement(value: 1_013.2, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_206_400),
            source: .forecast,
            retrievedAt: Date(timeIntervalSince1970: 1_797_206_000)
        )
        let expected = [false, false]

        let actual = [settled.supersedes(otherMoment), settled.supersedes(otherSource)]

        #expect(actual == expected)
    }

    @Test func noReadingsLeaveNone() {
        let readings: [PressureReading] = []

        let actual = readings.removingSuperseded()

        #expect(actual.isEmpty)
    }

    @Test func oneProvisionalReadingStays() {
        let reading = PressureReading(
            pressure: Measurement(value: 1_013.2, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_206_400),
            source: .weather,
            retrievedAt: Date(timeIntervalSince1970: 1_797_207_600)
        )
        let expected = [reading]

        let actual = [reading].removingSuperseded()

        #expect(actual == expected)
    }

    // Elements holding no reading always stay; of those holding one, the 15:00 estimate goes once
    // its settled reading is among them.
    @Test func anElementHoldingNoReadingStays() {
        let estimate = PressureReading(
            pressure: Measurement(value: 1_013.2, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_433_200),
            source: .weather,
            retrievedAt: Date(timeIntervalSince1970: 1_797_434_400)
        )
        let settled = PressureReading(
            pressure: Measurement(value: 1_014.0, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_433_200),
            source: .weather,
            retrievedAt: Date(timeIntervalSince1970: 1_797_437_100)
        )
        let elements: [PressureReading?] = [estimate, nil, settled]
        let expected: [PressureReading?] = [nil, settled]

        let actual = elements.removingSupersededReadings { $0 }

        #expect(actual == expected)
    }

    // A timestamp that isn't a number is no moment another reading shares, so neither of two such
    // readings, an estimate and a settled one, supersedes the other.
    @Test func readingsAtATimeThatIsNotANumberEachStay() {
        let estimate = PressureReading(
            pressure: Measurement(value: 1_013.2, unit: .hectopascals),
            timestamp: Date(timeIntervalSinceReferenceDate: .nan),
            source: .weather,
            retrievedAt: Date(timeIntervalSinceReferenceDate: -.infinity)
        )
        let settled = PressureReading(
            pressure: Measurement(value: 1_014.0, unit: .hectopascals),
            timestamp: Date(timeIntervalSinceReferenceDate: .nan),
            source: .weather
        )
        // A reading at a time that isn't a number equals no reading, itself included, so the readings
        // are told apart by their pressures.
        let expected = [estimate, settled].map(\.pressure)

        let actual = [estimate, settled].removingSuperseded().map(\.pressure)

        #expect(actual == expected)
    }

    // Two settled readings of 15:00, one retrieved at 16:05 and one at a time that isn't a number:
    // the same one stays whichever comes first.
    @Test func aRetrievalTimeThatIsNotANumberRanksTheSameWayInEitherOrder() {
        let dated = PressureReading(
            pressure: Measurement(value: 1_013.2, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_433_200),
            source: .weather,
            retrievedAt: Date(timeIntervalSince1970: 1_797_437_100)
        )
        let undated = PressureReading(
            pressure: Measurement(value: 1_014.0, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_433_200),
            source: .weather,
            retrievedAt: Date(timeIntervalSinceReferenceDate: .nan)
        )

        let actualForward = [dated, undated].removingSuperseded()
        let actualBackward = [undated, dated].removingSuperseded()

        // The reading retrieved at a time that isn't a number equals no reading, so the readings are
        // told apart by their pressures.
        let expectedCount = 1
        #expect(actualForward.count == expectedCount)
        #expect(actualForward.map(\.pressure) == actualBackward.map(\.pressure))
    }

    // The 15:00 estimate at 15:20, its settled reading at 16:05 and a copy of it carrying the air,
    // the 16:00 estimate, and two barometer readings at one moment: the settled pair, the 16:00
    // estimate and both barometer readings stay, in the order they came.
    @Test func everyReadingOfTheHighestStandingStaysInTheOrderTheyCame() {
        let early = PressureReading(
            pressure: Measurement(value: 1_013.2, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_206_400),
            source: .weather,
            retrievedAt: Date(timeIntervalSince1970: 1_797_207_600)
        )
        let settled = PressureReading(
            pressure: Measurement(value: 1_012.4, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_206_400),
            source: .weather,
            retrievedAt: Date(timeIntervalSince1970: 1_797_210_300)
        )
        let settledWithAir = PressureReading(
            pressure: Measurement(value: 1_012.4, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_206_400),
            source: .weather,
            airQuality: AirQuality(usAirQualityIndex: 42),
            retrievedAt: Date(timeIntervalSince1970: 1_797_210_300)
        )
        let next = PressureReading(
            pressure: Measurement(value: 1_011.9, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_210_000),
            source: .weather,
            retrievedAt: Date(timeIntervalSince1970: 1_797_210_300)
        )
        let barometer = PressureReading(
            pressure: Measurement(value: 99.1, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_206_400),
            source: .barometer
        )
        let barometerToo = PressureReading(
            pressure: Measurement(value: 99.2, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_206_400),
            source: .barometer
        )
        let expected = [settled, next, barometer, settledWithAir, barometerToo]

        let actual = [early, settled, next, barometer, settledWithAir, barometerToo].removingSuperseded()

        #expect(actual == expected)
    }

    @Test(.tags(.conformance))
    func aReadingsTimeOfRetrievalSurvivesEncodingAndDecoding() throws {
        let expected = PressureReading(
            pressure: Measurement(value: 101.325, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_206_400),
            source: .weather,
            retrievedAt: Date(timeIntervalSince1970: 1_797_207_600)
        )

        let data = try JSONEncoder().encode(expected)
        let actual = try JSONDecoder().decode(PressureReading.self, from: data)

        #expect(actual == expected)
    }

    // As a version before the time of retrieval encoded a reading.
    @Test(.tags(.conformance))
    func aReadingEncodedWithoutATimeOfRetrievalDecodesWithNone() throws {
        let original = PressureReading(
            pressure: Measurement(value: 101.325, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .weather
        )
        var object = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(original)) as? [String: Any])
        object.removeValue(forKey: "retrievedAt")
        let data = try JSONSerialization.data(withJSONObject: object)

        let actual = try JSONDecoder().decode(PressureReading.self, from: data)

        let expectedRetrievedAt: Date? = nil
        #expect(actual.retrievedAt == expectedRetrievedAt)
        #expect(actual == original)
    }

    // A naive reference: a reading stays unless another of them supersedes it.
    @Test("removingSuperseded keeps exactly the readings no other supersedes, in order", .tags(.randomized))
    func removingSupersededMatchesTheNaiveReference() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let count = generator.integer(in: 0 ... 12)
            let sources: [PressureSource] = [.weather, .barometer, .forecast]
            let readings = (0 ..< count).map { _ in
                let hour = 1_797_206_400 + 3_600 * TimeInterval(generator.integer(in: 0 ... 2))
                let retrieval: TimeInterval? = generator.bernoulli(0.25) ? nil : hour + 900 * TimeInterval(generator.integer(in: 0 ... 8))
                return PressureReading(
                    pressure: Measurement(value: generator.uniform(in: 990 ..< 1_030), unit: .hectopascals),
                    timestamp: Date(timeIntervalSince1970: hour),
                    source: sources[generator.integer(in: 0 ... 2)],
                    retrievedAt: retrieval.map(Date.init(timeIntervalSince1970:))
                )
            }
            let expected = readings.filter { reading in !readings.contains { $0.supersedes(reading) } }

            let actual = readings.removingSuperseded()

            #expect(actual == expected, "seed \(seed)")
        }
    }
}
