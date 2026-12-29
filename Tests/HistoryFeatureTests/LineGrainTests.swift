import Foundation
import Testing
@testable import AllWeatherChart
@testable import HistoryFeature

// The averages the plot of all the weather draws over long spans. The newest value stands at midnight,
// the start of Saturday, December 19, 2026, in UTC.
@Suite struct LineGrainTests {
    @Test(arguments: [
        (days: 0.0, expected: LineGrain.asRead), (days: 7, expected: .asRead), (days: 8, expected: .asRead),
        (days: 8.01, expected: .day), (days: 92, expected: .day), (days: 92.01, expected: .week), (days: 400, expected: .week)
    ]) func aLineIsAveragedByHowLongTheChartSpans(days: Double, expected: LineGrain) {
        let span = DateInterval(start: Date(timeIntervalSince1970: 1_797_638_400), duration: days * 86_400)

        #expect(LineGrain(of: span) == expected)
    }

    // An hour apart over two days: each day's 24 up to the newest, at the middle of them.
    @Test func aDaysPointIsTheMeanOfTheDayUpToTheNewestValue() {
        let midnight = Date(timeIntervalSince1970: 1_797_638_400)
        let points = (0 ..< 48).map { TimelinePoint(time: midnight.addingTimeInterval(Double($0 - 47) * 3_600), value: Double($0)) }
        let series = WeatherSeries(
            quantity: .pressure, spokenName: "Pressure", segments: [points], forecast: [points[47]],
            latest: .init(written: "47", spoken: "forty-seven", interval: DateInterval(start: midnight, duration: 3_600)),
            digits: { "\($0)" }, written: { "\($0)" }, spokenValue: { "\($0)" }, nothingToChart: ""
        )

        let sut = series.averaged(by: .day)

        #expect(sut.segments.map { $0.map(\.value) } == [[11.5, 35.5]])
        #expect(sut.segments.first?.map(\.time) == [midnight.addingTimeInterval(-35.5 * 3_600), midnight.addingTimeInterval(-11.5 * 3_600)])
        #expect(sut.latest?.written == "47")
        #expect(sut.forecast.count == 1)
        #expect(series.averaged(by: .asRead).segments.map(\.count) == [48])
    }

    // Nothing on the third day back: the line stops before it and starts again after it.
    @Test func aDayThatHoldsNothingBreaksTheLineRatherThanStandingAtZero() {
        let midnight = Date(timeIntervalSince1970: 1_797_638_400)
        let points = [-18, -4, -3, -1, 0].map { TimelinePoint(time: midnight.addingTimeInterval($0 * 21_600), value: 10 - $0) }
        let hours = [points[1], points[2]].map { TimelinePoint(time: $0.time.addingTimeInterval(-3 * 86_400), value: 30) }
        let series = WeatherSeries(
            quantity: .humidity, spokenName: "Humidity", segments: [[points[0]] + hours, [points[3], points[4]]], forecast: [], latest: nil,
            digits: { "\($0)" }, written: { "\($0)" }, spokenValue: { "\($0)" }, nothingToChart: ""
        )

        let sut = series.averaged(by: .day)

        #expect(sut.segments.count == 2)
        #expect(sut.segments.last?.map(\.value) == [10.5])
        #expect(sut.segments.joined().allSatisfy { $0.value > 0 })
    }

    // Ten days: the week up to the newest value, and three days of the one before, too few to stand for it.
    // Three days alone are all there is, and stay. A value every two hours, the whole days since the newest.
    @Test(arguments: [(days: 10, expected: [3.0]), (days: 3, expected: [1]), (days: 14, expected: [10, 3])])
    func aFirstWeekCutShortIsLeftOutUnlessItIsTheOnlyOne(days: Int, expected: [Double]) {
        let midnight = Date(timeIntervalSince1970: 1_797_638_400)
        let points = (0 ..< days * 12).reversed().map {
            TimelinePoint(time: midnight.addingTimeInterval(Double(-$0) * 7_200), value: Double($0 / 12))
        }
        let series = WeatherSeries(
            quantity: .temperature, spokenName: "Temperature", segments: [Array(points)], forecast: [], latest: nil,
            digits: { "\($0)" }, written: { "\($0)" }, spokenValue: { "\($0)" }, nothingToChart: ""
        )

        let actual = series.averaged(by: .week).segments.flatMap { $0.map(\.value) }

        #expect(actual == expected)
    }

    @Test func aSeriesWithNoPointsStaysEmpty() {
        let series = WeatherSeries(
            quantity: .airQuality, spokenName: "Air", segments: [], forecast: [], latest: nil,
            digits: { "\($0)" }, written: { "\($0)" }, spokenValue: { "\($0)" }, nothingToChart: "None."
        )

        #expect(series.averaged(by: .week).isEmpty)
    }
}
