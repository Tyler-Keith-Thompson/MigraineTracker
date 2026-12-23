import Foundation
import Testing
@testable import MigrainePrediction

// Dec 15, 2026; 1_797_379_200 is its midnight in GMT.
@Suite
struct QuietPeakTests {
    // A 07:40 peak with quiet hours ending at 07:45 is asked about as 07:00, never 08:00, after them.
    @Test func thePeakIsAskedAboutAtTheWholeHourItWasWorkedOutIn() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let quietSince = midnight.addingTimeInterval(-2 * 3_600)
        let expected = midnight.addingTimeInterval(7 * 3_600)

        let actual = QuietPeak(
            workedOutAt: midnight.addingTimeInterval(7 * 3_600 + 40 * 60),
            probability: 0.6,
            quietSince: quietSince,
            calendar: calendar
        ).hour

        #expect(actual == expected)
    }

    // Quiet from 22:20: a peak at 22:40 is asked about as 22:20, never 22:00, before them.
    @Test func aPeakInTheQuietHoursFirstHourIsAskedAboutAtTheirStart() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let quietSince = midnight.addingTimeInterval(22 * 3_600 + 20 * 60)
        let expected = quietSince

        let actual = QuietPeak(
            workedOutAt: midnight.addingTimeInterval(22 * 3_600 + 40 * 60),
            probability: 0.6,
            quietSince: quietSince,
            calendar: calendar
        ).hour

        #expect(actual == expected)
    }

    @Test func aPeakAtTheQuietHoursStartIsAskedAboutThen() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let quietSince = midnight.addingTimeInterval(22 * 3_600)
        let expected = quietSince

        let actual = QuietPeak(workedOutAt: quietSince, probability: 0.6, quietSince: quietSince, calendar: calendar).hour

        #expect(actual == expected)
    }

    // A zone half an hour off UTC names its own whole hours: 02:50 in Kolkata is asked about as 02:00
    // there, 20:30 UTC.
    @Test func theWholeHourIsThePersonsClocks() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Kolkata"))
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let expected = midnight.addingTimeInterval(20 * 3_600 + 30 * 60)

        let actual = QuietPeak(
            workedOutAt: midnight.addingTimeInterval(21 * 3_600 + 20 * 60),
            probability: 0.6,
            quietSince: midnight.addingTimeInterval(16 * 3_600 + 30 * 60),
            calendar: calendar
        ).hour

        #expect(actual == expected)
    }

    @Test func theProbabilityAndTheQuietHoursStartAreKept() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let quietSince = midnight.addingTimeInterval(-2 * 3_600)
        let expected = QuietPeak(hour: midnight.addingTimeInterval(3 * 3_600), probability: 0.7, quietSince: quietSince)

        let actual = QuietPeak(
            workedOutAt: midnight.addingTimeInterval(3 * 3_600 + 59 * 60),
            probability: 0.7,
            quietSince: quietSince,
            calendar: calendar
        )

        #expect(actual == expected)
    }
}
