import Foundation
import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing
@testable import MigrainePrediction

// Every moment on Dec 15, 2026 in GMT (1_797_379_200 is that midnight), so a minute past midnight is
// its offset from it.
@Suite
struct QuietHoursTests {
    private static let standardMinutes: [(Int, Bool)] = [
        (21 * 60 + 59, false),
        (22 * 60, true),
        (23 * 60 + 59, true),
        (0, true),
        (7 * 60 + 59, true),
        (8 * 60, false),
        (12 * 60, false)
    ]

    @Test(arguments: standardMinutes)
    func theStandardQuietHoursRunFromTenAtNightToEightInTheMorning(minute: Int, expected: Bool) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let sut = QuietHours.standard

        let actual = sut.contains(midnight.addingTimeInterval(TimeInterval(minute * 60)), in: calendar)

        #expect(actual == expected)
    }

    private static let elevenToHalfPastSixMinutes: [(Int, Bool)] = [
        (22 * 60 + 59, false),
        (23 * 60, true),
        (3 * 60, true),
        (6 * 60 + 29, true),
        (6 * 60 + 30, false)
    ]

    @Test(arguments: elevenToHalfPastSixMinutes)
    func aWindowFromElevenToHalfPastSixCrossesMidnight(minute: Int, expected: Bool) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let sut = try QuietHours(start: 23 * 60, end: 6 * 60 + 30)

        let actual = sut.contains(midnight.addingTimeInterval(TimeInterval(minute * 60)), in: calendar)

        #expect(actual == expected)
    }

    private static let oneToThreeMinutes: [(Int, Bool)] = [
        (12 * 60 + 59, false),
        (13 * 60, true),
        (14 * 60 + 59, true),
        (15 * 60, false),
        (2 * 60, false)
    ]

    @Test(arguments: oneToThreeMinutes)
    func aWindowFromOneToThreeInTheAfternoonHoldsOnlyThoseHours(minute: Int, expected: Bool) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let sut = try QuietHours(start: 13 * 60, end: 15 * 60)

        let actual = sut.contains(midnight.addingTimeInterval(TimeInterval(minute * 60)), in: calendar)

        #expect(actual == expected)
    }

    @Test func aStartEqualToTheEndHoldsNoMinute() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let sut = try QuietHours(start: 22 * 60, end: 22 * 60)

        let actual = (0 ..< QuietHours.minutesInADay).filter { sut.contains(midnight.addingTimeInterval(TimeInterval($0 * 60)), in: calendar) }

        #expect(sut.isEmpty)
        #expect(actual.isEmpty)
    }

    // The clock read is the calendar's: 22:00 in New York is 03:00 in GMT.
    @Test func theWindowIsReadOnThePersonsClock() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York") ?? .gmt
        let threeInTheMorningGMT = Date(timeIntervalSince1970: 1_797_379_200 + 3 * 3_600)

        let actual = QuietHours.standard.contains(threeInTheMorningGMT, in: calendar)

        #expect(actual)
    }

    @Test(arguments: [-1, 1_440])
    func aStartOutsideTheDayThrowsStartOutOfRange(start: Int) {
        #expect(throws: InvalidQuietHours.startOutOfRange) {
            try QuietHours(start: start, end: 0)
        }
    }

    @Test(arguments: [-1, 1_440])
    func anEndOutsideTheDayThrowsEndOutOfRange(end: Int) {
        #expect(throws: InvalidQuietHours.endOutOfRange) {
            try QuietHours(start: 0, end: end)
        }
    }

    @Test func theLastMinuteOfTheDayIsAStart() throws {
        let expected = 1_439

        let actual = try QuietHours(start: 1_439, end: 0).start

        #expect(actual == expected)
    }

    @Test func aMomentAfterMidnightIsInTheWindowThatBeganTheEveningBefore() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let expected = midnight.addingTimeInterval(-2 * 3_600)

        let actual = QuietHours.standard.start(ofWindowContaining: midnight.addingTimeInterval(2 * 3_600), in: calendar)

        #expect(actual == expected)
    }

    @Test func aMomentBeforeMidnightIsInTheWindowThatBeganThatEvening() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let expected = midnight.addingTimeInterval(22 * 3_600)

        let actual = QuietHours.standard.start(ofWindowContaining: midnight.addingTimeInterval(23 * 3_600), in: calendar)

        #expect(actual == expected)
    }

    @Test func aMomentOutsideTheWindowHasNoStart() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)

        let actual = QuietHours.standard.start(ofWindowContaining: midnight.addingTimeInterval(12 * 3_600), in: calendar)

        #expect(actual == nil)
    }

    @Test("A moment is quiet as the reference's minute-by-minute walk from the start says", .tags(.randomized))
    func containsIsTheReferences() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let start = generator.integer(in: 0 ... 1_439)
            let end = generator.integer(in: 0 ... 1_439)
            let minute = generator.integer(in: 0 ... 1_439)
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .gmt
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            // Walk from the start to the end a minute at a time; the minutes passed are the quiet ones.
            var quiet: Set<Int> = []
            var walker = start
            while walker != end {
                quiet.insert(walker)
                walker = (walker + 1) % 1_440
            }
            let expected = quiet.contains(minute)
            guard let sut = try? QuietHours(start: start, end: end) else {
                Issue.record("\(start) to \(end) should make quiet hours")
                return
            }

            let actual = sut.contains(midnight.addingTimeInterval(TimeInterval(minute * 60)), in: calendar)

            #expect(actual == expected, "seed \(seed): \(start) to \(end) at \(minute)")
        }
    }
}
