import Foundation
import PressureTimelineModule
import Testing
@testable import AllWeatherChart
@testable import HistoryFeature

// The EPA's categories at each edge of its breakpoints, by the index rounded to a whole number,
// and the words the callout and VoiceOver give an index.
@Suite
struct AirQualityWordsTests {
    @Test(arguments: [
        (0.0, "Good"), (50, "Good"), (50.49, "Good"), (50.5, "Moderate"), (51, "Moderate"), (100, "Moderate"),
        (101, "Unhealthy for Sensitive Groups"), (150, "Unhealthy for Sensitive Groups"), (151, "Unhealthy"), (200, "Unhealthy"),
        (201, "Very Unhealthy"), (300, "Very Unhealthy"), (301, "Hazardous"), (500, "Hazardous"), (999, "Hazardous"),
        (-1, "Good")
    ])
    func anIndexTakesTheEPACategoryOfItsWholeNumber(index: Double, expected: String) {
        let actual = AirQualityCategory(index: index).name

        #expect(actual == expected)
    }

    @Test func anIndexIsWrittenWithItsCategoryAndSpokenWithItInLowerCase() {
        let condition = ConditionTimeline.Condition.usAirQualityIndex
        let locale = Locale(identifier: "en_US")
        let expectedWritten = "151, Unhealthy"
        let expectedSpoken = "151, unhealthy"
        let expectedDigits = "151"

        let actualWritten = condition.written(150.6, locale: locale)
        let actualSpoken = condition.spoken(150.6, locale: locale)
        let actualDigits = condition.digits(150.6, locale: locale)

        #expect(actualWritten == expectedWritten)
        #expect(actualSpoken == expectedSpoken)
        #expect(actualDigits == expectedDigits)
    }
}
