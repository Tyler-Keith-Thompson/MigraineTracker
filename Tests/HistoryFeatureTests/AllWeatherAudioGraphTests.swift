import Foundation
import Testing
@testable import AllWeatherChart
@testable import HistoryFeature

@MainActor
@Suite struct AllWeatherAudioGraphTests {
    // The chart is given one at each moment a finger crosses, so its points' words wait until it is played.
    @Test func noPointIsPutInWordsUntilTheGraphIsAskedFor() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_638_400)
        let utc = try #require(TimeZone(identifier: "UTC"))
        let locale = Locale(identifier: "en_US")
        var said: [Double] = []
        let temperature = WeatherSeries(
            quantity: .temperature, spokenName: "Temperature",
            segments: [[.init(time: midnight, value: 40), .init(time: midnight + 3_600, value: 60)]],
            forecast: [.init(time: midnight + 3_600, value: 60), .init(time: midnight + 7_200, value: 50)],
            latest: nil, digits: { "\($0)" }, written: { "\($0)" },
            spokenValue: { said.append($0); return "\(Int($0)) degrees" }, nothingToChart: ""
        )
        let formatter = MomentFormatter(
            unit: .hectopascals, entries: [], locale: locale, calendar: Calendar(identifier: .gregorian), timeZone: utc,
            barometerIsOnThisDevice: true, deviceName: "iPhone", filter: .all, logHoldsOtherKinds: false
        )

        let sut = AllWeatherAudioGraph(
            plot: OverlaidPlot(weather: [temperature], health: [], domain: midnight ... midnight + 7_200),
            period: .week,
            timeStyle: Date.FormatStyle(date: .omitted, time: .omitted, locale: locale, timeZone: utc).hour(),
            formatter: formatter
        )
        let title = sut.title
        let saidBeforeAsking = said
        let actual = sut.makeChartDescriptor()

        #expect(title == "All weather over time, past week")
        #expect(saidBeforeAsking.isEmpty)
        #expect(actual.title == title)
        #expect(actual.series.map(\.name) == ["Temperature", "Forecast temperature"])
        #expect(actual.series.map { $0.dataPoints.map(\.label) } == [["40 degrees", "60 degrees"], ["60 degrees", "50 degrees"]])
    }
}
