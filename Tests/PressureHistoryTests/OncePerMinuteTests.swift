import Foundation
import Generators
import MigraineTrackerTestSupport
import PressureHistory
import PropertyBased
import Sampling
import Testing

// The recorder's cap: the first reading of each whole minute since 1970 is let through, the rest of
// the minute held back.
@Suite("OncePerMinute")
struct OncePerMinuteTests {
    @Test func theFirstReadingIsLetThrough() {
        var sut = OncePerMinute()
        let timestamp = Date(timeIntervalSince1970: 1_797_349_320)

        let actual = sut.admit(timestamp)

        #expect(actual)
    }

    @Test func aSecondReadingInTheSameMinuteIsHeldBack() {
        var sut = OncePerMinute()
        let first = Date(timeIntervalSince1970: 1_797_349_320)
        let second = Date(timeIntervalSince1970: 1_797_349_379.999)
        _ = sut.admit(first)

        let actual = sut.admit(second)

        #expect(!actual)
    }

    @Test func theFirstReadingOfTheNextMinuteIsLetThrough() {
        var sut = OncePerMinute()
        let first = Date(timeIntervalSince1970: 1_797_349_379)
        let next = Date(timeIntervalSince1970: 1_797_349_380)
        _ = sut.admit(first)

        let actual = sut.admit(next)

        #expect(actual)
    }

    @Test func minutesAreWholeMinutesSince1970NotSixtySecondsFromTheFirstReading() {
        var sut = OncePerMinute()
        let late = Date(timeIntervalSince1970: 1_797_349_379)
        let soonAfter = Date(timeIntervalSince1970: 1_797_349_381)
        let expected = [true, true]

        let actual = [sut.admit(late), sut.admit(soonAfter)]

        #expect(actual == expected)
    }

    @Test func aReadingFromAnEarlierMinuteIsLetThroughAsAClockSetBack() {
        var sut = OncePerMinute()
        let later = Date(timeIntervalSince1970: 1_797_349_380)
        let earlier = Date(timeIntervalSince1970: 1_797_349_320)
        _ = sut.admit(later)

        let actual = sut.admit(earlier)

        #expect(actual)
    }

    @Test func aHeldBackReadingDoesNotMoveTheMinute() {
        var sut = OncePerMinute()
        let timestamps = [0.0, 30, 59, 60, 61].map(Date.init(timeIntervalSince1970:))
        let expected = [true, false, false, true, false]

        let actual = timestamps.map { sut.admit($0) }

        #expect(actual == expected)
    }

    @Test func minutesBefore1970RoundDown() {
        var sut = OncePerMinute()
        let timestamps = [-61.0, -60, -1, 0].map(Date.init(timeIntervalSince1970:))
        let expected = [true, true, false, true]

        let actual = timestamps.map { sut.admit($0) }

        #expect(actual == expected)
    }

    // Times past what an Int of minutes holds are filed at the end they are past, and a time that
    // isn't a number in the first minute, rather than trapping.
    @Test func timesPastAnIntOfMinutesAreClampedRatherThanTrapping() {
        var sut = OncePerMinute()
        let timestamps = [
            Date(timeIntervalSince1970: .infinity),
            Date(timeIntervalSince1970: .greatestFiniteMagnitude),
            Date(timeIntervalSince1970: -.infinity),
            Date(timeIntervalSince1970: -.greatestFiniteMagnitude),
            Date(timeIntervalSince1970: .nan),
            Date(timeIntervalSince1970: 59)
        ]
        let expected = [true, false, true, false, true, false]

        let actual = timestamps.map { sut.admit($0) }

        #expect(actual == expected)
    }

    // propertyCheck supplies only the seed; every value is drawn through SwiftPRNG's
    // platform-stable draws, so a failure replays from the seed in its message. Timestamps fall in a
    // few minutes, at fractional seconds, sometimes going back, so the minutes repeat and turn back.
    @Test("The recorder lets through what a naive reference does", .tags(.randomized))
    func theRecorderMatchesANaiveReference() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let timestamps = (0 ..< generator.integer(in: 0 ... 30)).map { _ in
                Date(timeIntervalSince1970: generator.uniform(in: -120 ..< 300))
            }
            // A reading is kept when no reading has been kept yet, or the last kept one's minute,
            // worked out by flooring seconds over sixty, differs from its own.
            var lastKeptMinute: Double?
            let expected = timestamps.map { timestamp in
                let minute = (timestamp.timeIntervalSince1970 / 60).rounded(.down)
                guard minute != lastKeptMinute else { return false }
                lastKeptMinute = minute
                return true
            }
            var sut = OncePerMinute()

            let actual = timestamps.map { sut.admit($0) }

            #expect(actual == expected, "seed \(seed)")
        }
    }
}
