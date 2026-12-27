import Foundation
import IntentSupport
import Testing

@Suite
struct WeatherAgeTests {
    // Whole hours, rounded down; days from two of them on. Three hours to the second is still recent.
    @Test(arguments: [
        (-60.0, nil),
        (0, nil),
        (10_800, nil),
        (10_801, "The newest weather is 3 hours old."),
        (21_599, "The newest weather is 5 hours old."),
        (172_799, "The newest weather is 47 hours old."),
        (172_800, "The newest weather is 2 days old."),
        (259_199, "The newest weather is 2 days old."),
        (259_200, "The newest weather is 3 days old.")
    ])
    func theAgeIsSaidOnceTheWeatherIsOverThreeHoursOld(age: TimeInterval, expected: String?) {
        let timestamp = Date(timeIntervalSince1970: 1_797_433_200)
        let now = timestamp.addingTimeInterval(age)

        let actual = WeatherAge.sentence(timestamp, now: now)
        let isStale = WeatherAge.isStale(timestamp, now: now)

        #expect(actual == expected)
        #expect(isStale == (expected != nil))
    }
}
