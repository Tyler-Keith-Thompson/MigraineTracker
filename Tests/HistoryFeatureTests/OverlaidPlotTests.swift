import Foundation
import HealthService
import HealthTimelineModule
import Testing
@testable import AllWeatherChart
@testable import HistoryFeature

// Where the lines, the bars and the levels stand on the plot of all the weather. Midnight is the start of
// Saturday, December 19, 2026, in UTC, and the times are hours after it.
@Suite struct OverlaidPlotTests {
    // 1000 to 1020 hPa over the line and its forecast, the low the forecast's: each from the foot of the
    // weather's part of the plot to its top.
    @Test func aLineRunsFromItsOwnLowToItsOwnHighItsForecastIncluded() {
        let midnight = Date(timeIntervalSince1970: 1_797_638_400)
        let pressure = WeatherSeries(
            quantity: .pressure, spokenName: "Pressure",
            segments: [[.init(time: midnight, value: 1_010), .init(time: midnight + 3_600, value: 1_020)]],
            forecast: [.init(time: midnight + 3_600, value: 1_020), .init(time: midnight + 7_200, value: 1_000)],
            latest: nil, digits: { "\($0)" }, written: { "\($0)" }, spokenValue: { "\($0)" }, nothingToChart: ""
        )
        let series = OverlaidSeries.weather(.pressure)

        let sut = OverlaidPlot(weather: [pressure], health: [], domain: midnight ... midnight + 7_200)

        #expect(sut.extremes(of: series) == 1_000 ... 1_020)
        #expect(abs(sut.height(of: 1_000, in: series) - 0.06) < 0.0001)
        #expect(abs(sut.height(of: 1_010, in: series) - 0.53) < 0.0001)
        #expect(abs(sut.height(of: 1_020, in: series) - 1) < 0.0001)
        #expect(sut.fitted(pressure.segments[0], of: .pressure).map(\.time) == [midnight, midnight + 3_600])
        // The forecast's end rather than the line's.
        #expect(sut.ends[series].map { abs($0 - 0.06) < 0.0001 } == true)
    }

    @Test func aLineWhoseValuesAreAllOneStandsHalfwayUpItsPart() {
        let midnight = Date(timeIntervalSince1970: 1_797_638_400)
        let humidity = WeatherSeries(
            quantity: .humidity, spokenName: "Humidity",
            segments: [[.init(time: midnight, value: 50), .init(time: midnight + 3_600, value: 50)]],
            forecast: [], latest: nil, digits: { "\($0)" }, written: { "\($0)" }, spokenValue: { "\($0)" }, nothingToChart: ""
        )

        let sut = OverlaidPlot(weather: [humidity], health: [], domain: midnight ... midnight + 3_600)

        #expect(abs(sut.height(of: 50, in: .weather(.humidity)) - 0.53) < 0.0001)
    }

    // At the hours of its points, between two, before the first, in the gap from 2:00 to 4:00 AM, and in
    // the forecast after it.
    @Test(arguments: [
        (hours: 0.0, expected: 0.06), (hours: 0.5, expected: 0.295), (hours: 1, expected: 0.53), (hours: -1, expected: nil),
        (hours: 3, expected: nil), (hours: 4, expected: 1), (hours: 5.5, expected: 0.53), (hours: 7.5, expected: nil)
    ] as [(hours: Double, expected: Double?)])
    func aMomentCrossesALineWhereItStandsAndNotInAGap(hours: Double, expected: Double?) {
        let midnight = Date(timeIntervalSince1970: 1_797_638_400)
        let temperature = WeatherSeries(
            quantity: .temperature, spokenName: "Temperature",
            segments: [
                [.init(time: midnight, value: 0), .init(time: midnight + 3_600, value: 10), .init(time: midnight + 7_200, value: 20)],
                [.init(time: midnight + 14_400, value: 20)]
            ],
            forecast: [.init(time: midnight + 14_400, value: 20), .init(time: midnight + 25_200, value: 0)],
            latest: nil, digits: { "\($0)" }, written: { "\($0)" }, spokenValue: { "\($0)" }, nothingToChart: ""
        )
        let sut = OverlaidPlot(weather: [temperature], health: [], domain: midnight ... midnight + 25_200)

        let actual = sut.crossings(at: midnight + hours * 3_600)[.weather(.temperature)]

        #expect(actual.map { ($0 * 1_000).rounded() } == expected.map { ($0 * 1_000).rounded() })
    }

    @Test func aSeriesWithNothingIsNotDrawnAndHasNoEndAndNoCrossing() {
        let midnight = Date(timeIntervalSince1970: 1_797_638_400)
        let air = WeatherSeries(
            quantity: .airQuality, spokenName: "Air", segments: [], forecast: [], latest: nil,
            digits: { "\($0)" }, written: { "\($0)" }, spokenValue: { "\($0)" }, nothingToChart: "None."
        )

        let sut = OverlaidPlot(weather: [air], health: [], domain: midnight ... midnight + 3_600)

        #expect(sut.drawn.isEmpty)
        #expect(sut.ends.isEmpty)
        #expect(sut.crossings(at: midnight).isEmpty)
        #expect(sut.extremes(of: .weather(.airQuality)) == nil)
        #expect(sut.extremes(of: .health(.sleep)) == nil)
    }

    // Nights of 4 and 8 hours and variabilities of 40 and 80 ms: sleep from the plot's foot in proportion
    // to its hours, the levels over the longest night, and the weather over both.
    @Test func sleepStandsOnTheFootAndTheVariabilityAndTheWeatherKeepClearOfIt() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_638_400)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let span = DateInterval(start: midnight.addingTimeInterval(-3 * 86_400), end: midnight.addingTimeInterval(15 * 3_600))
        let recorded = [(-1.0, 4.0), (0, 8)].map { day, hours in
            let start = midnight.addingTimeInterval(day * 86_400)
            return HealthSample(start: start, end: start.addingTimeInterval(hours * 3_600), value: hours * 10)
        }
        let samples = HealthSamples([.sleep: recorded, .heartRateVariability: recorded])
        let health = HistoryHealth(period: .week, timeline: HealthTimeline(samples, over: span, calendar: calendar)).series(over: .week)

        let sut = OverlaidPlot(weather: [], health: health, domain: span.start ... span.end)
        let sleep = OverlaidSeries.health(.sleep)
        let variability = OverlaidSeries.health(.heartRateVariability)

        #expect(sut.drawn == [sleep, variability])
        #expect(sut.height(of: 0, in: sleep) == 0)
        #expect(abs(sut.height(of: 8, in: sleep) - 2 * sut.height(of: 4, in: sleep)) < 0.0001)
        #expect(sut.span(of: sleep).upperBound <= 0.25)
        #expect(sut.span(of: sleep).upperBound < sut.span(of: variability).lowerBound)
        #expect(WeatherSeries.Quantity.allCases.allSatisfy { sut.span(of: variability).upperBound < sut.span(of: .weather($0)).lowerBound })
        #expect(sut.ends == [sleep: sut.span(of: sleep).upperBound, variability: sut.span(of: variability).upperBound])
    }
}
