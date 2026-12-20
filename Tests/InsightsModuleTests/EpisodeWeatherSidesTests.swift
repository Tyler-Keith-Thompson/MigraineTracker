// What each side of an episode's card says, from hand-made weather: one line for each part of the
// weather that did something unusual for the hour, the rest in a word. A rate is unusual below 1 in
// 4. Each test is self-contained.

import Foundation
import Testing
@testable import InsightsModule

@Suite("InsightsModule: the sides of an episode's card")
struct EpisodeWeatherSidesTests {
    // The pressure fell over every span, rarest over 12 hours (1 day in 20); the temperature fell
    // 12 °C over 6 hours and 11 over 3, both on none of the days, so the larger stands; the humidity
    // rose 8 points over 24 hours on 1 day in 2 and moved under 5 points otherwise, as on ordinary
    // days.
    @Test func beforeGivesEachUnusualPartItsRarestSpanAndTheRestInAWord() {
        let none = BaseRate(ordinaryDays: 20, exposedOrdinaryDays: 0)
        let pressure12 = ChangeBefore(quantity: .pressure, hours: 12, change: -2, rate: BaseRate(ordinaryDays: 20, exposedOrdinaryDays: 1))
        let temperature6 = ChangeBefore(quantity: .temperature, hours: 6, change: -12, rate: none)
        let weather = EpisodeWeather(
            start: Date(timeIntervalSince1970: 1_797_718_200),
            pressure: 1_013,
            before: [
                ChangeBefore(quantity: .pressure, hours: 3, change: -1.2, rate: BaseRate(ordinaryDays: 20, exposedOrdinaryDays: 4)),
                pressure12,
                ChangeBefore(quantity: .pressure, hours: 24, change: -3, rate: BaseRate(ordinaryDays: 20, exposedOrdinaryDays: 2)),
                ChangeBefore(quantity: .temperature, hours: 3, change: -11, rate: none),
                temperature6,
                ChangeBefore(quantity: .humidity, hours: 3, change: 2, rate: nil),
                ChangeBefore(quantity: .humidity, hours: 24, change: 8, rate: BaseRate(ordinaryDays: 20, exposedOrdinaryDays: 10))
            ],
            after: [],
            hoursAfterKnown: 8,
            low: nil
        )
        let expected = WeatherSide(unusual: [pressure12, temperature6], ordinary: [.humidity], steady: [])

        let actual = weather.beforeSide

        #expect(actual == expected)
    }

    // A part that moved under its smallest notable change over every span held steady, however rare
    // that was; one with no rate on any span shows its largest change; a part with no reading isn't
    // named.
    @Test func beforeCallsSmallChangesSteadyAndShowsAChangeWithNoRate() {
        let humidity6 = ChangeBefore(quantity: .humidity, hours: 6, change: 9, rate: nil)
        let weather = EpisodeWeather(
            start: Date(timeIntervalSince1970: 1_797_718_200),
            pressure: 1_013,
            before: [
                ChangeBefore(quantity: .pressure, hours: 3, change: -0.8, rate: BaseRate(ordinaryDays: 20, exposedOrdinaryDays: 0)),
                ChangeBefore(quantity: .humidity, hours: 3, change: 6, rate: nil),
                humidity6
            ],
            after: [],
            hoursAfterKnown: 8,
            low: nil
        )
        let expected = WeatherSide(unusual: [humidity6], ordinary: [], steady: [.pressure])

        let actual = weather.beforeSide

        #expect(actual == expected)
    }

    // After: the temperature dropped over 3 hours on 1 day in 10 and over 6 on 1 in 10 too, so the
    // larger, 7 °C, stands; the humidity rose over 6 hours on 1 day in 3, as on ordinary days; the
    // pressure didn't fall, so it isn't named; all three together came, so they stand last whatever
    // their rate.
    @Test func afterGivesEachUnusualPartItsRarestEventThenAllThreeTogether() {
        let rare = BaseRate(ordinaryDays: 20, exposedOrdinaryDays: 2)
        let temperature6 = EventOccurrence(event: .temperatureDroppedOverSixHours, size: -7, rate: rare)
        let common = BaseRate(ordinaryDays: 20, exposedOrdinaryDays: 10)
        let together = EventOccurrence(event: .pressureFellAsAirCooledAndDampened, size: nil, rate: common)
        let weather = EpisodeWeather(
            start: Date(timeIntervalSince1970: 1_797_718_200),
            pressure: 1_013,
            before: [],
            after: [
                EventOccurrence(event: .temperatureDroppedOverThreeHours, size: -4, rate: rare),
                temperature6,
                EventOccurrence(event: .humidityRoseOverSixHours, size: 18, rate: BaseRate(ordinaryDays: 21, exposedOrdinaryDays: 7)),
                together
            ],
            hoursAfterKnown: 8,
            low: nil
        )
        let expected = WeatherSide(unusual: [temperature6, together], ordinary: [.humidity], steady: [])

        let actual = weather.afterSide

        #expect(actual == expected)
    }

    // A rate of exactly 1 in 4 is ordinary; just under it is unusual.
    @Test(arguments: [(5, false), (4, true)])
    func aRateOfOneInFourIsOrdinary(exposed: Int, unusual: Bool) {
        let change = ChangeBefore(quantity: .pressure, hours: 12, change: -2, rate: BaseRate(ordinaryDays: 20, exposedOrdinaryDays: exposed))
        let weather = EpisodeWeather(
            start: Date(timeIntervalSince1970: 1_797_718_200), pressure: 1_013, before: [change], after: [], hoursAfterKnown: 8, low: nil
        )

        let actual = weather.beforeSide.unusual == [change]

        #expect(actual == unusual)
    }

    // An early sign says which way a part of the weather went when it is a fall of the pressure,
    // from the weather or the barometer, over a day or in 3 hours, a fall of the temperature or a
    // rise of the humidity over a day; a rise of the pressure or the temperature, and anything else,
    // says none the summary could.
    @Test func anEarlySignSaysWhichWayAPartOfTheWeatherWent() {
        let expected: [Exposure: WeatherChange] = [
            .weatherPressureFellOverDay: .pressureFell,
            .weatherPressureFellFast: .pressureFell,
            .barometerPressureFellFast: .pressureFell,
            .temperatureFellOverDay: .temperatureFell,
            .humidityRoseOverDay: .humidityRose
        ]

        let actual = Dictionary(uniqueKeysWithValues: Exposure.allCases.compactMap { exposure in exposure.weatherChange.map { (exposure, $0) } })

        #expect(actual == expected)
    }
}
