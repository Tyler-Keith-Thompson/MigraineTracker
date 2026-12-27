import Foundation
import Testing
@testable import SiriIntents

// Now is 2026-12-16 15:44 UTC, 1_797_435_840, a Wednesday.
@Suite
struct SpokenTimeTests {
    private static let day: TimeInterval = 86_400

    // On the person's clock, by the day told from today.
    @Test(arguments: [
        (0.0, "en_US", "at 3:44\u{202F}PM"),
        (3_600, "en_GB", "at 14:44"),
        (56_640, "en_US", "at 12:00\u{202F}AM"),
        (57_600, "en_US", "yesterday at 11:44\u{202F}PM"),
        (2 * day, "en_US", "on December 14 at 3:44\u{202F}PM"),
        (2 * day, "en_GB", "on 14 December at 15:44"),
        (365 * day, "en_US", "on December 16, 2025 at 3:44\u{202F}PM")
    ])
    func theDayIsToldFromToday(ago: TimeInterval, locale: String, expected: String) {
        let now = Date(timeIntervalSince1970: 1_797_435_840)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt

        let actual = SpokenTime.phrase(now.addingTimeInterval(-ago), now: now, locale: Locale(identifier: locale), calendar: calendar)

        #expect(actual == expected)
    }
}
