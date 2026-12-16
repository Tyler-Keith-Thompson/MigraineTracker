import BarometerService
import Foundation
import PressureTrend
import PressureUnits
import Testing
@testable import HomeFeature

@Suite
struct PressureTendencyLabelTests {
    @Test func aFallInHectopascalsReadsFallingWithTheChange() {
        let now = Date(timeIntervalSince1970: 1_797_349_200)
        let tendency = PressureTendency(
            readings: [
                PressureReading(
                    pressure: Measurement(value: 1_015.0, unit: .hectopascals),
                    timestamp: now.addingTimeInterval(-3 * 3_600),
                    source: .weather
                ),
                PressureReading(pressure: Measurement(value: 1_013.5, unit: .hectopascals), timestamp: now, source: .weather)
            ],
            at: now
        )
        let expectedSymbol: String? = "arrow.down"
        let expectedTitle = "Falling"
        let expectedDetails = ["-1.5 hPa in 3 hours"]
        let expectedAccessibilityLabel = "Pressure falling, -1.5 hectopascals in 3 hours"

        let actual = PressureTendencyLabel(tendency, in: .hectopascals, locale: Locale(identifier: "en_US"))

        #expect(actual.symbolName == expectedSymbol)
        #expect(actual.title == expectedTitle)
        #expect(actual.details == expectedDetails)
        #expect(actual.accessibilityLabel == expectedAccessibilityLabel)
    }

    @Test func theChangesShowInInchesOfMercuryForAPersonWhoReadsThem() {
        let now = Date(timeIntervalSince1970: 1_797_349_200)
        let tendency = PressureTendency(
            readings: [
                PressureReading(
                    pressure: Measurement(value: 1_020.0, unit: .hectopascals),
                    timestamp: now.addingTimeInterval(-24 * 3_600),
                    source: .weather
                ),
                PressureReading(
                    pressure: Measurement(value: 1_016.0, unit: .hectopascals),
                    timestamp: now.addingTimeInterval(-3 * 3_600),
                    source: .weather
                ),
                PressureReading(pressure: Measurement(value: 1_013.5, unit: .hectopascals), timestamp: now, source: .weather)
            ],
            at: now
        )
        // 2.5 hPa is 0.074 inHg, and 6.5 hPa is 0.192 inHg.
        let expectedSymbol: String? = "arrow.down.circle.fill"
        let expectedTitle = "Falling fast"
        let expectedDetails = ["-0.07 inHg in 3 hours", "-0.19 inHg in 24 hours"]
        let expectedAccessibilityLabel = "Pressure falling fast, -0.07 inches of mercury in 3 hours, -0.19 inches of mercury in 24 hours"

        let actual = PressureTendencyLabel(tendency, in: .inchesOfMercury, locale: Locale(identifier: "en_US"))

        #expect(actual.symbolName == expectedSymbol)
        #expect(actual.title == expectedTitle)
        #expect(actual.details == expectedDetails)
        #expect(actual.accessibilityLabel == expectedAccessibilityLabel)
    }

    @Test(arguments: [(1.5, "arrow.up", "Rising"), (0.5, "arrow.right", "Steady")])
    func risingAndSteadyHaveAnArrowOfTheirOwn(change: Double, expectedSymbol: String, expectedTitle: String) {
        let now = Date(timeIntervalSince1970: 1_797_349_200)
        let tendency = PressureTendency(
            readings: [
                PressureReading(
                    pressure: Measurement(value: 1_000.0, unit: .hectopascals),
                    timestamp: now.addingTimeInterval(-3 * 3_600),
                    source: .weather
                ),
                PressureReading(pressure: Measurement(value: 1_000.0 + change, unit: .hectopascals), timestamp: now, source: .weather)
            ],
            at: now
        )

        let actual = PressureTendencyLabel(tendency, in: .hectopascals, locale: Locale(identifier: "en_US"))

        #expect(actual.symbolName == expectedSymbol)
        #expect(actual.title == expectedTitle)
    }

    @Test func anUnknownTrendSaysWhatItWaitsForAndHasNoArrow() {
        let now = Date(timeIntervalSince1970: 1_797_349_200)
        let tendency = PressureTendency(
            readings: [
                PressureReading(pressure: Measurement(value: 1_013.5, unit: .hectopascals), timestamp: now, source: .weather)
            ],
            at: now
        )
        let expectedSymbol: String? = nil
        let expectedTitle = "No trend yet"
        let expectedDetails = ["It shows once weather data for the last 3 hours is in."]
        let expectedAccessibilityLabel = "No pressure trend yet. It shows once weather data for the last 3 hours is in."

        let actual = PressureTendencyLabel(tendency, in: .hectopascals, locale: Locale(identifier: "en_US"))

        #expect(actual.symbolName == expectedSymbol)
        #expect(actual.title == expectedTitle)
        #expect(actual.details == expectedDetails)
        #expect(actual.accessibilityLabel == expectedAccessibilityLabel)
    }

    @Test func anUnknownTrendStillShowsTheDaysChangeWhenTheReadingsTellIt() {
        let now = Date(timeIntervalSince1970: 1_797_349_200)
        let tendency = PressureTendency(
            readings: [
                PressureReading(
                    pressure: Measurement(value: 1_020.0, unit: .hectopascals),
                    timestamp: now.addingTimeInterval(-24 * 3_600),
                    source: .weather
                ),
                PressureReading(pressure: Measurement(value: 1_013.5, unit: .hectopascals), timestamp: now, source: .weather)
            ],
            at: now
        )
        let expectedSymbol: String? = nil
        let expectedTitle = "No trend yet"
        let expectedDetails = ["It shows once weather data for the last 3 hours is in.", "-6.5 hPa in 24 hours"]
        let expectedAccessibilityLabel = "No pressure trend yet. It shows once weather data for the last 3 hours is in. -6.5 hectopascals in 24 hours"

        let actual = PressureTendencyLabel(tendency, in: .hectopascals, locale: Locale(identifier: "en_US"))

        #expect(actual.symbolName == expectedSymbol)
        #expect(actual.title == expectedTitle)
        #expect(actual.details == expectedDetails)
        #expect(actual.accessibilityLabel == expectedAccessibilityLabel)
    }
}
