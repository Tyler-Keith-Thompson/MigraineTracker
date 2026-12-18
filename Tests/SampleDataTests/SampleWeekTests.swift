import BarometerService
import Foundation
import PressureTrend
@testable import SampleData
import Testing

// Times count from 2026-12-16 00:00 UTC, a whole hour since 1970. Seed 7 throughout unless a test
// compares seeds.
@Suite
struct SampleWeekTests {
    @Test func aWeekHoldsAnHourlyWeatherReadingAMinutelyBarometerReadingForThreeHoursAndThreeMigraines() {
        let end = Date(timeIntervalSince1970: 1_797_379_200 + 1_234)
        let expectedWeather = 168
        let expectedBarometer = 180
        let expectedReadings = 348
        let expectedMigraines = 3

        let actual = SampleWeek(endingAt: end, seed: 7)

        #expect(actual.weather.count == expectedWeather)
        #expect(actual.barometer.count == expectedBarometer)
        #expect(actual.readings.count == expectedReadings)
        #expect(actual.migraineStarts.count == expectedMigraines)
    }

    @Test func weatherReadingsFallOnEachWholeHourOfTheWeekUpToTheHourTheEndFallsIn() {
        let midnight = 1_797_379_200.0
        let end = Date(timeIntervalSince1970: midnight + 3_599)
        let expected = (0 ..< 168).map { Date(timeIntervalSince1970: midnight - 167 * 3_600 + Double($0) * 3_600) }

        let actual = SampleWeek(endingAt: end, seed: 7).weather.map(\.timestamp)

        #expect(actual == expected)
    }

    @Test func anEndOnAWholeHourIsTheLastWeatherReadingsTime() {
        let end = Date(timeIntervalSince1970: 1_797_379_200)
        let expected = end

        let actual = SampleWeek(endingAt: end, seed: 7).weather.last?.timestamp

        #expect(actual == expected)
    }

    @Test func barometerReadingsFallOnEachWholeMinuteOfTheLastThreeHoursUpToTheEndsMinute() {
        let minute = 1_797_379_200.0 + 3_540
        let end = Date(timeIntervalSince1970: minute + 59.5)
        let expected = (0 ..< 180).map { Date(timeIntervalSince1970: minute - 179 * 60 + Double($0) * 60) }

        let actual = SampleWeek(endingAt: end, seed: 7).barometer.map(\.timestamp)

        #expect(actual == expected)
    }

    @Test func everyReadingIsTheWeatherSourcesOrTheBarometersAsItsListSays() {
        let end = Date(timeIntervalSince1970: 1_797_379_200)
        let expectedWeather: Set<PressureSource> = [.weather]
        let expectedBarometer: Set<PressureSource> = [.barometer]

        let actual = SampleWeek(endingAt: end, seed: 7)

        #expect(Set(actual.weather.map(\.source)) == expectedWeather)
        #expect(Set(actual.barometer.map(\.source)) == expectedBarometer)
        #expect(actual.readings == actual.weather + actual.barometer)
    }

    @Test func everyWeatherReadingCarriesConditionsWithNoValuesAndNoBarometerReadingAny() {
        let end = Date(timeIntervalSince1970: 1_797_379_200)
        let expectedWeather: Set<WeatherConditions?> = [WeatherConditions()]
        let expectedBarometer: Set<WeatherConditions?> = [nil]

        let actual = SampleWeek(endingAt: end, seed: 7)

        #expect(Set(actual.weather.map(\.conditions)) == expectedWeather)
        #expect(Set(actual.barometer.map(\.conditions)) == expectedBarometer)
    }

    @Test func everyWeatherReadingCarriesAirQualityWithNoValuesAndNoBarometerReadingAny() {
        let end = Date(timeIntervalSince1970: 1_797_379_200)
        let expectedWeather: Set<AirQuality?> = [AirQuality()]
        let expectedBarometer: Set<AirQuality?> = [nil]

        let actual = SampleWeek(endingAt: end, seed: 7)

        #expect(Set(actual.weather.map(\.airQuality)) == expectedWeather)
        #expect(Set(actual.barometer.map(\.airQuality)) == expectedBarometer)
    }

    @Test func theWeatherDropsAtLeastEightHectopascalsOverTheTwelveHoursOfTheDrop() throws {
        let end = Date(timeIntervalSince1970: 1_797_379_200)
        let minimumDrop = 8.0

        let sut = SampleWeek(endingAt: end, seed: 7)
        let first = try #require(sut.weather.first { $0.timestamp == sut.drop.start })
        let last = try #require(sut.weather.first { $0.timestamp == sut.drop.end })
        let actual = first.pressure.converted(to: .hectopascals).value - last.pressure.converted(to: .hectopascals).value

        #expect(actual >= minimumDrop)
    }

    @Test func theDropRunsOverTheWeeksLastTwelveHoursEndingAtItsNewestHour() {
        let end = Date(timeIntervalSince1970: 1_797_379_200 + 1_234)
        let expected = DateInterval(
            start: Date(timeIntervalSince1970: 1_797_379_200 - 12 * 3_600),
            end: Date(timeIntervalSince1970: 1_797_379_200)
        )

        let sut = SampleWeek(endingAt: end, seed: 7)
        let actual = sut.drop

        #expect(actual == expected)
        #expect(sut.weather.last?.timestamp == expected.end)
    }

    // The levels without noise, worked by hand. The tide is 0 at whole multiples of six hours, +0.4
    // at hour 5 of every 12 (0.8 × sin 150°) and -0.4 at hour 11 (0.8 × sin 330°); the drop starts at
    // hour 155 and falls 10/12 hPa an hour, on past hour 167.
    @Test func theLevelIsTheBaselineBeforeTheDropThenFallsTenByTheNewestHourAndOnAfter() {
        let hours: [Double] = [0, 150, 155, 161, 167, 168]
        let expected = [1_015.0, 1_015, 1_014.6, 1_010.4, 1_004.6, 1_015 - 10 * 13 / 12.0]

        let actual = hours.map { SampleWeek.level(atHour: $0) }

        for (actual, expected) in zip(actual, expected) {
            #expect(abs(actual - expected) < 1e-9)
        }
    }

    @Test func theTideAddsPointEightAtThreeHoursAndTakesItAwayAtNine() {
        let hours: [Double] = [3, 9]
        let expected = [1_015.8, 1_014.2]

        let actual = hours.map { SampleWeek.level(atHour: $0) }

        for (actual, expected) in zip(actual, expected) {
            #expect(abs(actual - expected) < 1e-9)
        }
    }

    @Test func eachWeatherReadingDrawsItsOwnNoiseWithinAQuarterHectopascalOfTheLevel() {
        let end = Date(timeIntervalSince1970: 1_797_379_200)
        let tolerance = 0.25

        let actual = SampleWeek(endingAt: end, seed: 7).weather.enumerated().map { hour, reading in
            reading.pressure.converted(to: .hectopascals).value - SampleWeek.level(atHour: Double(hour))
        }

        #expect(actual.allSatisfy { abs($0) <= tolerance })
        #expect(Set(actual).count == actual.count)
    }

    @Test func eachBarometerReadingIsTwelveHectopascalsBelowTheLevelWithNoiseOfItsOwnWithinAFiftiethOfOne() {
        let end = Date(timeIntervalSince1970: 1_797_379_200 + 1_800)
        let weekStart = 1_797_379_200.0 - 167 * 3_600
        let offset = 12.0
        let tolerance = 0.05

        let actual = SampleWeek(endingAt: end, seed: 7).barometer.map { reading in
            let hour = (reading.timestamp.timeIntervalSince1970 - weekStart) / 3_600
            return reading.pressure.converted(to: .hectopascals).value - (SampleWeek.level(atHour: hour) - offset)
        }

        #expect(actual.allSatisfy { abs($0) <= tolerance })
        #expect(Set(actual).count == actual.count)
    }

    @Test func oneMigraineStartsInTheLastDayWithinThreeHoursOfTheDropsStart() {
        let end = Date(timeIntervalSince1970: 1_797_379_200)
        let expected = 1

        let sut = SampleWeek(endingAt: end, seed: 7)
        let lastDay = DateInterval(start: end.addingTimeInterval(-24 * 3_600), end: end)
        let actual = sut.migraineStarts.count { lastDay.contains($0) && abs($0.timeIntervalSince(sut.drop.start)) <= 3 * 3_600 }

        #expect(actual == expected)
    }

    @Test func theMigrainesStartEarlyMidweekAndAsTheDropStartsEarliestFirstOnWholeMinutes() throws {
        let end = Date(timeIntervalSince1970: 1_797_379_200)
        let weekStart = 1_797_379_200.0 - 167 * 3_600

        let actual = SampleWeek(endingAt: end, seed: 7).migraineStarts.map { $0.timeIntervalSince1970 - weekStart }

        try #require(actual.count == 3)
        #expect(actual[0] >= 6 * 3_600 && actual[0] < 66 * 3_600)
        #expect(actual[1] >= 80 * 3_600 && actual[1] < 130 * 3_600)
        #expect(actual[2] >= 152 * 3_600 && actual[2] < 158 * 3_600)
        #expect(actual.allSatisfy { $0.truncatingRemainder(dividingBy: 60) == 0 })
    }

    // What the home screen reads at the week's newest hour: the weather's readings alone, as Home's
    // trend does.
    @Test func atTheNewestHourTheWeatherIsFallingAndHasFallenMoreThanSixInTheDay() throws {
        let end = Date(timeIntervalSince1970: 1_797_379_200 + 1_234)
        let fallingTrends: Set<PressureTendency.Trend> = [.falling, .fallingFast]
        let highRisk = -6.0

        let sut = SampleWeek(endingAt: end, seed: 7)
        let newest = try #require(sut.weather.last?.timestamp)
        let actual = PressureTendency(readings: sut.weather, at: newest)

        #expect(fallingTrends.contains(actual.trend))
        let dayChange = try #require(actual.twentyFourHourChange?.converted(to: .hectopascals).value)
        #expect(dayChange <= highRisk)
    }

    @Test func theSameEndAndSeedGiveTheSameWeek() {
        let end = Date(timeIntervalSince1970: 1_797_379_200 + 77)

        let expected = SampleWeek(endingAt: end, seed: 7)
        let actual = SampleWeek(endingAt: end, seed: 7)

        #expect(actual == expected)
    }

    @Test func anotherSeedDrawsOtherNoiseAndOtherMigraineTimes() {
        let end = Date(timeIntervalSince1970: 1_797_379_200)

        let first = SampleWeek(endingAt: end, seed: 7)
        let actual = SampleWeek(endingAt: end, seed: 8)

        #expect(actual.weather != first.weather)
        #expect(actual.barometer != first.barometer)
        #expect(actual.migraineStarts != first.migraineStarts)
        #expect(actual.drop == first.drop)
    }

    @Test func anEndThatIsNotANumberGivesAFullWeekOfUndatedReadingsRatherThanTrapping() {
        let end = Date(timeIntervalSince1970: .nan)
        let expectedReadings = 348
        let expectedMigraines = 3

        let actual = SampleWeek(endingAt: end, seed: 7)

        #expect(actual.readings.count == expectedReadings)
        #expect(actual.migraineStarts.count == expectedMigraines)
        #expect(actual.readings.allSatisfy { $0.timestamp.timeIntervalSince1970.isNaN })
    }

    @Test func aWeekEndingInTheDistantFutureStillHoldsAFullWeek() {
        let end = Date.distantFuture
        let expectedReadings = 348

        let actual = SampleWeek(endingAt: end, seed: 7)

        #expect(actual.readings.count == expectedReadings)
        #expect(actual.readings.allSatisfy { $0.timestamp <= end })
    }
}
