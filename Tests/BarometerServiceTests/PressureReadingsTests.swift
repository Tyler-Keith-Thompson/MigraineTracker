import BarometerService
import Foundation
import MigraineTrackerTestSupport
import Testing

@Suite(.timeLimit(.minutes(1)))
struct PressureReadingsTests {
    @Test func readingsComeOutInTheOrderTheyAreYieldedAndFinishingEndsThemWithNoError() async throws {
        let first = PressureReading(
            pressure: Measurement(value: 101.1, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let second = PressureReading(
            pressure: Measurement(value: 1009, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 2),
            source: .barometer
        )
        let sut = PressureReadings { continuation in
            continuation.yield(first)
            continuation.yield(second)
            continuation.finish()
        }
        let expected = [first, second]

        var actual: [PressureReading] = []
        for try await reading in sut {
            actual.append(reading)
        }

        #expect(actual == expected)
    }

    @Test func noReadingsBeforeFinishingEndsTheIterationAtOnce() async throws {
        let sut = PressureReadings { continuation in
            continuation.finish()
        }

        var iterator = sut.makeAsyncIterator()
        let actual = try await iterator.next()

        #expect(actual == nil)
    }

    @Test func finishingWithAnErrorThrowsItAfterTheReadingsThenEnds() async throws {
        let reading = PressureReading(
            pressure: Measurement(value: 101.1, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let sut = PressureReadings { continuation in
            continuation.yield(reading)
            continuation.finish(throwing: .notAuthorized)
        }
        let expectedError = BarometerError.notAuthorized

        var iterator = sut.makeAsyncIterator()
        let actualFirst = try await iterator.next()
        var actualError: BarometerError?
        do {
            _ = try await iterator.next()
        } catch {
            actualError = error
        }
        let actualAfterError = try await iterator.next()

        #expect(actualFirst == reading)
        #expect(actualError == expectedError)
        #expect(actualAfterError == nil)
    }

    @Test func readingsYieldedAfterFinishingAreDropped() async throws {
        let reading = PressureReading(
            pressure: Measurement(value: 101.1, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let sut = PressureReadings { continuation in
            continuation.finish()
            continuation.yield(reading)
        }

        var iterator = sut.makeAsyncIterator()
        let actual = try await iterator.next()

        #expect(actual == nil)
    }

    @Test func iteratingAgainRunsTheBuildClosureAgain() async throws {
        let reading = PressureReading(
            pressure: Measurement(value: 101.1, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let sut = PressureReadings { continuation in
            continuation.yield(reading)
            continuation.finish()
        }
        let expected = [reading, reading]

        var actual: [PressureReading] = []
        for try await reading in sut {
            actual.append(reading)
        }
        for try await reading in sut {
            actual.append(reading)
        }

        #expect(actual == expected)
    }

    @Test(.tags(.conformance)) func aReadingDecodesFromItsEncodingUnchanged() throws {
        let expected = PressureReading(
            pressure: Measurement(value: 101.325, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1_700_000_000),
            source: .barometer
        )

        let data = try JSONEncoder().encode(expected)
        let actual = try JSONDecoder().decode(PressureReading.self, from: data)

        #expect(actual == expected)
    }
}
