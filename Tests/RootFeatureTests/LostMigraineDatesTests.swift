import Foundation
import MigraineLog
import Mockable
import Testing
@testable import RootFeature

@Suite
struct LostMigraineDatesTests {
    /// An entry's start, the time now, the time zone and the words.
    struct Written: Sendable {
        let start: TimeInterval
        let now: TimeInterval
        let timeZone: String
        let words: String
    }

    // Now is 2026-12-15 15:52 UTC twice, then 2027-01-01 at 05:30 UTC, then at 04:30 UTC, still 2026 in New York.
    @Test(arguments: [
        Written(start: 1_797_349_320, now: 1_797_349_920, timeZone: "UTC", words: "Tuesday, December 15 at 3:42\u{202F}PM"),
        Written(start: 1_765_813_320, now: 1_797_349_920, timeZone: "UTC", words: "Monday, December 15, 2025 at 3:42\u{202F}PM"),
        Written(start: 1_797_349_320, now: 1_798_781_400, timeZone: "UTC", words: "Tuesday, December 15, 2026 at 3:42\u{202F}PM"),
        Written(start: 1_797_349_320, now: 1_798_777_800, timeZone: "America/New_York", words: "Tuesday, December 15 at 10:42\u{202F}AM")
    ])
    func aStartHasItsYearOnlyWhenItIsntThisOne(written: Written) throws {
        let clock = MockWallClock()
        given(clock).now.willReturn(Date(timeIntervalSince1970: written.now))
        let sut = LostMigraineDates(
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: try #require(TimeZone(identifier: written.timeZone)),
            clock: clock
        )

        let actual = sut.dayAndTime(Date(timeIntervalSince1970: written.start))

        #expect(actual == written.words)
    }
}
