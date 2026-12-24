import BarometerService
import Foundation
import Testing
@testable import HomeFeature

// Which reading the home screen shows as its figure, folded as the screen folds them.
@Suite
struct RecentReadingsShownTests {
    @Test func untilAWeatherReadingArrivesTheBarometersIsShown() {
        let barometer = PressureReading(
            pressure: Measurement(value: 843.6, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_349_200),
            source: .barometer
        )
        let expected = ShownPressure.barometer(barometer)

        let actual = RecentReadings(barometer).readingHistory(at: 0).merging([]).shown

        #expect(actual == expected)
    }

    @Test func theHistorysNewestWeatherReadingIsShownWithTheBarometersNewest() {
        let now = Date(timeIntervalSince1970: 1_797_349_200)
        let barometer = PressureReading(pressure: Measurement(value: 843.6, unit: .hectopascals), timestamp: now, source: .barometer)
        let older = PressureReading(
            pressure: Measurement(value: 1_019, unit: .hectopascals),
            timestamp: now.addingTimeInterval(-7_200),
            source: .weather
        )
        let newest = PressureReading(
            pressure: Measurement(value: 1_018, unit: .hectopascals),
            timestamp: now.addingTimeInterval(-3_600),
            source: .weather
        )
        let expected = ShownPressure.weather(newest, barometer: barometer)

        let actual = RecentReadings(barometer).readingHistory(at: 0).merging([newest, older]).shown

        #expect(actual == expected)
    }

    @Test func aLaterBarometerReadingReplacesTheEarlierBesideTheWeathers() {
        let now = Date(timeIntervalSince1970: 1_797_349_200)
        let first = PressureReading(pressure: Measurement(value: 843.6, unit: .hectopascals), timestamp: now, source: .barometer)
        let second = PressureReading(
            pressure: Measurement(value: 843.1, unit: .hectopascals),
            timestamp: now.addingTimeInterval(60),
            source: .barometer
        )
        let weather = PressureReading(
            pressure: Measurement(value: 1_018, unit: .hectopascals),
            timestamp: now.addingTimeInterval(-600),
            source: .weather
        )
        let expected = ShownPressure.weather(weather, barometer: second)

        let actual = RecentReadings(first).readingHistory(at: 0).merging([weather]).adding(second).shown

        #expect(actual == expected)
    }

    @Test func storedWeatherReadingsAloneAreShownWithNoBarometerReading() throws {
        let hour = Date(timeIntervalSince1970: 1_797_346_800)
        let older = PressureReading(
            pressure: Measurement(value: 1_019, unit: .hectopascals),
            timestamp: hour.addingTimeInterval(-3_600),
            source: .weather
        )
        let newest = PressureReading(pressure: Measurement(value: 1_018, unit: .hectopascals), timestamp: hour, source: .weather)
        let expected = ShownPressure.weather(newest, barometer: nil)

        let actual = try #require(RecentReadings(stored: [newest, older])).shown

        #expect(actual == expected)
    }

    @Test func noStoredReadingsMakeNoRecentReadings() {
        let actual = RecentReadings(stored: [])

        #expect(actual == nil)
    }

    // The fill's newest hour is before the barometer's reading: the trend stays at the barometer's
    // time, and the figure moves to the fill's hour.
    @Test func storedReadingsOlderThanTheNewestLeaveItTheNewest() {
        let now = Date(timeIntervalSince1970: 1_797_349_200)
        let barometer = PressureReading(pressure: Measurement(value: 843.6, unit: .hectopascals), timestamp: now, source: .barometer)
        let stored = PressureReading(
            pressure: Measurement(value: 1_018, unit: .hectopascals),
            timestamp: now.addingTimeInterval(-1_200),
            source: .weather
        )

        let sut = RecentReadings(barometer).adding(stored: [stored])

        #expect(sut.newest == barometer)
        #expect(sut.shown == .weather(stored, barometer: barometer))
    }

    @Test func aStoredReadingLaterThanTheNewestBecomesTheNewest() {
        let now = Date(timeIntervalSince1970: 1_797_349_200)
        let barometer = PressureReading(pressure: Measurement(value: 843.6, unit: .hectopascals), timestamp: now, source: .barometer)
        let stored = PressureReading(
            pressure: Measurement(value: 1_018, unit: .hectopascals),
            timestamp: now.addingTimeInterval(600),
            source: .weather
        )

        let actual = RecentReadings(barometer).adding(stored: [stored]).newest

        #expect(actual == stored)
    }
}
