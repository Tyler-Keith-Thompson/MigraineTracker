import BarometerService
import Foundation
import HealthService
import PressureHistory
import PressureUnits
import Testing
@testable import AllWeatherChart
@testable import HistoryFeature

// What the chart of all the weather asks Health for, which bounds the read. Now is Tuesday, December 15,
// 2026, 3:00 PM UTC.
@Suite
struct HistoryHealthRequestTests {
    @Test(arguments: HistoryPeriod.allCases) func withNoWeatherAndNoEntryOnlyTheWholeHistoryAsksForNothing(period: HistoryPeriod) async {
        let now = Date(timeIntervalSince1970: 1_797_346_800)
        let interval = period.interval(endingAt: now, in: Calendar(identifier: .gregorian))
        let charts = await PressureCharts.charting([], over: period, in: interval, unit: .hectopascals, temperatureUnit: .celsius)

        let sut = HistoryHealth.Request(charts: charts, starts: [], calendar: Calendar(identifier: .gregorian), timeZone: .gmt)

        #expect(sut?.span == (period == .all ? nil : interval))
    }

    // From the earlier of the first entry and the first weather, never the distant past.
    @Test(arguments: [(-10.0, -10.0), (-2, -5)])
    func theWholeHistoryIsReadFromItsFirstWeatherOrEntry(entryDay: Double, expectedDay: Double) async {
        let now = Date(timeIntervalSince1970: 1_797_346_800)
        let interval = HistoryPeriod.all.interval(endingAt: now, in: Calendar(identifier: .gregorian))
        let reading = PressureReading(
            pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: now.addingTimeInterval(-5 * 86_400), source: .weather
        )
        let charts = await PressureCharts.charting([.reading(reading)], over: .all, in: interval, unit: .hectopascals, temperatureUnit: .celsius)
        let expected = DateInterval(start: now.addingTimeInterval(expectedDay * 86_400), end: now)

        let sut = HistoryHealth.Request(
            charts: charts, starts: [now.addingTimeInterval(entryDay * 86_400)], calendar: Calendar(identifier: .gregorian), timeZone: .gmt
        )

        #expect(sut?.span == expected)
    }

    @Test(arguments: [HistorySeries.pressure, .temperature, .humidity, .airQuality, .barometer])
    func anotherChartAsksForNothing(series: HistorySeries) async {
        let now = Date(timeIntervalSince1970: 1_797_346_800)
        let interval = HistoryPeriod.week.interval(endingAt: now, in: Calendar(identifier: .gregorian))
        let charts = await PressureCharts.charting([], over: .week, in: interval, unit: .hectopascals, temperatureUnit: .celsius)

        let sut = HistoryView.PressureState.loaded(charts, .init())

        #expect(sut.healthRequest(for: series, starts: [], calendar: Calendar(identifier: .gregorian), timeZone: .gmt) == nil)
        #expect(sut.healthRequest(for: .allWeather, starts: nil, calendar: Calendar(identifier: .gregorian), timeZone: .gmt) != nil)
        #expect(HistoryView.PressureState.loading.healthRequest(for: .allWeather, starts: [], calendar: .current, timeZone: .gmt) == nil)
    }
}
