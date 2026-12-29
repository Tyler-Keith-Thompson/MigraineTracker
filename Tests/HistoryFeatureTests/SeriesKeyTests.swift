import SwiftUI
import Testing
import ViewInspector
@testable import AllWeatherChart
@testable import HistoryFeature

// The key under the plot of all the weather, by itself; HistoryViewAllWeatherTests has it on the screen.
@MainActor
@Suite struct SeriesKeyTests {
    @Test func anEntrySaysItsNameItsValueAndWhatATapDoes() throws {
        let entries = [
            SeriesKey.Entry(series: .weather(.temperature), value: "52°F", time: nil, spoken: "Latest 52 degrees Fahrenheit.", isDrawn: true),
            SeriesKey.Entry(series: .health(.sleep), value: "7 h", time: "Dec 15", spoken: "Latest 7 hours.", isDrawn: true)
        ]

        let sut = SeriesKey(entries: entries, forward: .constant([.health(.sleep)]))
        let temperature = try sut.inspect().find(viewWithAccessibilityIdentifier: "temperatureKey")
        let sleep = try sut.inspect().find(viewWithAccessibilityIdentifier: "sleepKey")

        #expect(try temperature.accessibilityLabel().string() == "Temperature")
        #expect(try temperature.accessibilityValue().string() == "Latest 52 degrees Fahrenheit.")
        #expect(try temperature.accessibilityHint().string() == "Brings it forward on the chart")
        #expect(try temperature.find(text: "52°F").string() == "52°F")
        #expect(try sleep.accessibilityLabel().string() == "Sleep")
        #expect(try sleep.accessibilityHint().string() == "Shows every line alike again")
        #expect(try sleep.find(text: "Dec 15").string() == "Dec 15")
    }

    @Test func aTapBringsTheSeriesForwardBesideTheOthersAndASecondTakesItAloneOut() throws {
        let entries = [WeatherSeries.Quantity.pressure, .temperature, .humidity].map {
            SeriesKey.Entry(series: .weather($0), value: "1", time: nil, spoken: "One.", isDrawn: true)
        }
        let pressure = OverlaidSeries.weather(.pressure)
        let temperature = OverlaidSeries.weather(.temperature)
        let humidity = OverlaidSeries.weather(.humidity)
        let expected: [Set<OverlaidSeries>] = [
            [pressure], [pressure, humidity], [pressure, humidity, temperature], [pressure, temperature], [temperature], []
        ]
        var forward: Set<OverlaidSeries> = []
        var actual: [Set<OverlaidSeries>] = []

        for key in ["pressureKey", "humidityKey", "temperatureKey", "humidityKey", "pressureKey", "temperatureKey"] {
            let sut = SeriesKey(entries: entries, forward: Binding { forward } set: { forward = $0 })
            try sut.inspect().find(viewWithAccessibilityIdentifier: key).button().tap()
            actual.append(forward)
        }

        #expect(actual == expected)
    }

    @Test func voiceOverHearsWhichEntriesArePickedAndWhatATapOnEachDoes() throws {
        let entries = [WeatherSeries.Quantity.pressure, .temperature, .humidity].map {
            SeriesKey.Entry(series: .weather($0), value: "1", time: nil, spoken: "One.", isDrawn: true)
        }

        let sut = SeriesKey(entries: entries, forward: .constant([.weather(.pressure), .weather(.humidity)]))
        let actual = try ["pressureKey", "temperatureKey", "humidityKey"].map {
            try sut.inspect().find(viewWithAccessibilityIdentifier: $0)
        }

        #expect(try actual.map { try $0.accessibilityTraits().contains(.isSelected) } == [true, false, true])
        #expect(try actual.map { try $0.accessibilityHint().string() } == [
            "Takes it out of those brought forward", "Brings it forward on the chart", "Takes it out of those brought forward"
        ])
    }

    // The air was picked over a period that held some; the pressure is then the only one the plot brings forward.
    @Test func aPickedSeriesThatIsNotDrawnReadsAsNotPicked() throws {
        let entries = [
            SeriesKey.Entry(series: .weather(.pressure), value: "1", time: nil, spoken: "One.", isDrawn: true),
            SeriesKey.Entry(series: .weather(.airQuality), value: "No data", time: nil, spoken: "None.", isDrawn: false)
        ]

        let sut = SeriesKey(entries: entries, forward: .constant([.weather(.pressure), .weather(.airQuality)]))
        let pressure = try sut.inspect().find(viewWithAccessibilityIdentifier: "pressureKey")
        let air = try sut.inspect().find(viewWithAccessibilityIdentifier: "airQualityKey")

        #expect(try pressure.accessibilityHint().string() == "Shows every line alike again")
        #expect(try air.accessibilityTraits().contains(.isSelected) == false)
        #expect(try air.accessibilityHint().string().isEmpty)
    }

    @Test func aSeriesThatIsNotDrawnIsOffAndSaysWhy() throws {
        let entry = SeriesKey.Entry(
            series: .weather(.airQuality), value: "No data", time: nil, spoken: "No air quality data for this period yet.", isDrawn: false
        )

        let sut = SeriesKey(entries: [entry], forward: .constant([]))
        let actual = try sut.inspect().find(viewWithAccessibilityIdentifier: "airQualityKey")

        #expect(try actual.button().isDisabled())
        #expect(try actual.find(text: "No data").string() == "No data")
        #expect(try actual.accessibilityValue().string() == "No air quality data for this period yet.")
        #expect(try actual.accessibilityHint().string().isEmpty)
    }

    @Test func theHeadingWritesTheTimeOnlyWhenThereIsOne() throws {
        let timed = AllWeatherHeader(time: "Latest: Dec 15, 3:00 PM")
        let untimed = AllWeatherHeader(time: nil)

        #expect(try timed.inspect().find(viewWithAccessibilityIdentifier: "allWeatherTime").text().string() == "Latest: Dec 15, 3:00 PM")
        #expect(throws: InspectionError.self) { try untimed.inspect().find(viewWithAccessibilityIdentifier: "allWeatherTime") }
        #expect(try untimed.inspect().find(text: "All weather").string() == "All weather")
    }
}
