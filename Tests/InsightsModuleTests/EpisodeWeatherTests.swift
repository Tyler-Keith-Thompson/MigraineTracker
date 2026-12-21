// What an episode's card and a summary read from hand-made changes: when a change is steady, rare or
// common, which change is the rarest on a card, and when a low is notable.
// A rate is rare below 1 in 4 and common from 1 in 2. Each test is self-contained.

import Foundation
import Testing
@testable import InsightsModule

@Suite("InsightsModule: a card's changes and how ordinary they are")
struct EpisodeWeatherTests {
    // A change is steady under its quantity's smallest notable change whichever way it went: 1 hPa,
    // 2 °C, 5 points, each named at the edge and steady just under it, a fall or a rise.
    @Test(arguments: [
        (WeatherQuantity.pressure, -1.0, false), (.pressure, 1, false), (.pressure, -0.99, true), (.pressure, 0.99, true),
        (.temperature, -2, false), (.temperature, 1.99, true), (.humidity, 5, false), (.humidity, -4.99, true)
    ])
    func aChangeIsSteadyOnlyWhenSmallEitherWay(quantity: WeatherQuantity, change: Double, expected: Bool) {
        let sut = QuantityChange(quantity: quantity, change: change, rate: nil)

        let actual = sut.isSteady

        #expect(actual == expected)
    }

    // Each quantity reads one span: 12 hours for the pressure, 6 for the
    // temperature and the humidity.
    @Test(arguments: [(WeatherQuantity.pressure, 12), (.temperature, 6), (.humidity, 6)])
    func eachQuantityReadsItsOwnSpan(quantity: WeatherQuantity, expected: Int) {
        let sut = QuantityChange(quantity: quantity, change: -3, rate: nil)

        let actual = sut.hours

        #expect(actual == expected)
        #expect(quantity.span == expected)
    }

    // A rate of exactly 1 in 4 isn't rare; just under it is; no rate is never rare.
    @Test(arguments: [(5, false), (4, true)] as [(Int?, Bool)] + [(nil, false)])
    func aRateUnderOneInFourIsRare(exposed: Int?, expected: Bool) {
        let rate = exposed.map { BaseRate(ordinaryDays: 20, exposedOrdinaryDays: $0) }
        let change = QuantityChange(quantity: .pressure, change: -2, rate: rate)
        let shared = SharedChange(change: .pressureFell, episodes: 2, typicalSize: -2, rate: rate)

        let actual = change.isRare

        #expect(actual == expected)
        #expect(shared.isRare == expected)
    }

    // A shared change is common from half the ordinary days on: 10 of 20 is, 9 isn't, and no rate
    // isn't.
    @Test(arguments: [(10, true), (9, false)] as [(Int?, Bool)] + [(nil, false)])
    func aSharedChangeIsCommonFromHalfTheOrdinaryDays(exposed: Int?, expected: Bool) {
        let rate = exposed.map { BaseRate(ordinaryDays: 20, exposedOrdinaryDays: $0) }
        let sut = SharedChange(change: .temperatureFell, episodes: 2, typicalSize: -10, rate: rate)

        let actual = sut.isCommon

        #expect(actual == expected)
        #expect(sut.hours == 6)
    }

    // The pressure fell 2 hPa on 3 days in 20, the temperature 12 °C on 1 in 20, the humidity
    // rose 8 points on none of 20 but under its smallest notable change it would be steady. The
    // humidity is rarest.
    @Test func theRarestIsTheChangeOrdinaryDaysMatchedLeastOften() {
        let humidity = QuantityChange(quantity: .humidity, change: 8, rate: BaseRate(ordinaryDays: 20, exposedOrdinaryDays: 0))
        let weather = EpisodeWeather(
            start: Date(timeIntervalSince1970: 1_797_718_200),
            pressure: 1_013,
            around: [
                QuantityChange(quantity: .pressure, change: -2, rate: BaseRate(ordinaryDays: 20, exposedOrdinaryDays: 3)),
                QuantityChange(quantity: .temperature, change: -12, rate: BaseRate(ordinaryDays: 20, exposedOrdinaryDays: 1)),
                humidity
            ],
            low: nil
        )

        let actual = weather.rarest

        #expect(actual == humidity)
    }

    // A tie of rates goes to the larger change for its quantity: 12 °C is six steps of 2 °C, 3 hPa
    // three steps of 1 hPa.
    @Test func aTieOfRatesGoesToTheLargerChangeForItsQuantity() {
        let temperature = QuantityChange(quantity: .temperature, change: -12, rate: BaseRate(ordinaryDays: 20,
            exposedOrdinaryDays: 1))
        let weather = EpisodeWeather(
            start: Date(timeIntervalSince1970: 1_797_718_200),
            pressure: 1_013,
            around: [QuantityChange(quantity: .pressure, change: -3, rate: BaseRate(ordinaryDays: 20, exposedOrdinaryDays: 1)), temperature],
            low: nil
        )

        let actual = weather.rarest

        #expect(actual == temperature)
    }

    // Nothing rare: a change on 1 day in 4, a steady change on none, and one without a rate.
    @Test func noRareChangeHasNoRarest() {
        let weather = EpisodeWeather(
            start: Date(timeIntervalSince1970: 1_797_718_200),
            pressure: 1_013,
            around: [
                QuantityChange(quantity: .pressure, change: -2, rate: BaseRate(ordinaryDays: 20, exposedOrdinaryDays: 5)),
                QuantityChange(quantity: .temperature, change: -1, rate: BaseRate(ordinaryDays: 20, exposedOrdinaryDays: 0)),
                QuantityChange(quantity: .humidity, change: 30, rate: nil)
            ],
            low: nil
        )

        let actual = weather.rarest

        #expect(actual == nil)
    }

    // A change goes its way by the smallest notable change at the edge, and not just under it or the
    // other way.
    @Test(arguments: [
        (WeatherChange.pressureFell, -1.0, true), (.pressureFell, -0.99, false), (.pressureFell, 1, false),
        (.temperatureFell, -2, true), (.temperatureFell, -1.99, false), (.humidityRose, 5, true), (.humidityRose, 4.99, false),
        (.humidityRose, -5, false)
    ])
    func aChangeIsNotableFromItsSmallestNotableChangeItsWay(change: WeatherChange, size: Double, expected: Bool) {
        let actual = change.isNotable(size)

        #expect(actual == expected)
    }

    // A low is notable from a fall of 1 hPa: the twice-daily tide's 0.6 hPa dip isn't, 0.99 isn't,
    // 1 is.
    @Test(arguments: [(0.6, false), (0.99, false), (1.0, true), (9.1, true)])
    func aLowIsNotableFromAFallOfOneHectopascal(fall: Double, expected: Bool) {
        let sut = LowAhead(
            startLevel: 1_013.5, lowLevel: 1_013.5 - fall, hoursToLow: 6, hoursKnown: 24, roseAfter: true, isLowestOfWeek: true,
            isBelowTenthPercentile: false
        )

        let actual = sut.isNotable

        #expect(actual == expected)
        #expect(sut.keptFalling)
    }
}
