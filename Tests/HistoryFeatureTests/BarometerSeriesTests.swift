import BarometerService
import Foundation
import PressureHistory
import PressureUnits
import Testing
@testable import AllWeatherChart
@testable import HistoryFeature

// The barometer's line beside the weather's, over each length of chart. The history ends at midnight, the
// start of Saturday, December 19, 2026, in UTC. The weather swings on a front, and the barometer, at sea
// level but reading 10 hPa less, follows it but where a test has it depart.
@Suite(.timeLimit(.minutes(1)))
struct BarometerSeriesTests {
    // A departure of 8 hPa for six hours yesterday, as the lines are read.
    @Test(arguments: [HistoryPeriod.day, .week])
    func byTheHourEachPointStandsAsFarFromThePressuresAsTheBarometerDeparted(period: HistoryPeriod) async throws {
        let midnight = Date(timeIntervalSince1970: 1_797_638_400)
        let hours = period == .day ? 23 : 7 * 24
        let entries = (-hours ... 0).flatMap { hour -> [PressureHistoryEntry] in
            let time = midnight + Double(hour) * 3_600
            let weather = 1_012 + Double(abs(hour) % 12)
            let next = 1_012 + Double(abs(hour + 1) % 12)
            let departure: Double = (-14 ... -9).contains(hour) ? -8 : 0
            return [
                .reading(PressureReading(pressure: Measurement(value: weather, unit: .hectopascals), timestamp: time, source: .weather)),
                .reading(PressureReading(
                    pressure: Measurement(value: (hour == 0 ? weather : (weather + next) / 2) - 10 + departure, unit: .hectopascals),
                    timestamp: time, source: .barometer
                ))
            ]
        }
        let interval = DateInterval(start: midnight - Double(hours) * 3_600, end: midnight)
        let charts = await PressureCharts.charting(entries, over: period, in: interval, unit: .hectopascals, temperatureUnit: .celsius)
        let pressure = try #require(charts.series(in: Locale(identifier: "en_US")).first)

        let sut = try #require(charts.barometerSeries(beside: pressure, by: .asRead, in: Locale(identifier: "en_US")))

        let line = pressure.segments.flatMap(\.self)
        let points = sut.segments.flatMap(\.self)
        #expect(sut.segments.count == 1)
        #expect(points.map(\.time) == line.map(\.time))
        let gaps = zip(points, line).map { $0.value - $1.value }
        #expect(gaps.enumerated().allSatisfy { index, gap in
            abs(gap - ((-14 ... -9).contains(index - hours) ? -8 : 0)) < 1e-9
        })
        #expect(sut.latest.written == "1002 hPa")
        // 1012 less the 10 it always reads under.
        #expect(points.last?.reading == 1_002)
    }

    // The same six hours are lost in a month's daily averages, and nothing is drawn; two whole days of
    // them aren't, nor is a week in half a year's.
    @Test(arguments: [
        (period: HistoryPeriod.month, departs: 6, expected: false),
        (.month, 48, true),
        (.all, 6, false),
        (.all, 48, false)
    ])
    func byTheDayAndTheWeekItIsDrawnOnlyWhereItsAverageStillDeparts(period: HistoryPeriod, departs: Int, expected: Bool) async throws {
        let midnight = Date(timeIntervalSince1970: 1_797_638_400)
        let days = period == .month ? 30 : 180
        let entries = (-days * 24 ... 0).flatMap { hour -> [PressureHistoryEntry] in
            let time = midnight + Double(hour) * 3_600
            let departure: Double = (-240 ..< -240 + departs).contains(hour) ? -8 : 0
            return [
                .reading(PressureReading(pressure: Measurement(value: 1_012, unit: .hectopascals), timestamp: time, source: .weather)),
                .reading(PressureReading(pressure: Measurement(value: 1_002 + departure, unit: .hectopascals), timestamp: time, source: .barometer))
            ]
        }
        let interval = DateInterval(start: midnight - Double(days) * 86_400, end: midnight)
        let charts = await PressureCharts.charting(entries, over: period, in: interval, unit: .hectopascals, temperatureUnit: .celsius)
        let grain = LineGrain(of: interval)
        let pressure = try #require(charts.series(in: Locale(identifier: "en_US")).first).averaged(by: grain)

        let sut = charts.barometerSeries(beside: pressure, by: grain, in: Locale(identifier: "en_US"))

        #expect(grain == (period == .month ? .day : .week))
        #expect((sut != nil) == expected)
        if let sut {
            let line = pressure.segments.flatMap(\.self)
            let points = sut.segments.flatMap(\.self)
            #expect(points.map(\.time) == line.map(\.time))
            // A day runs to midnight, its last hour in, so the first of the 48 hours is the end of a third day.
            #expect(points.filter { $0.value < 1_005 }.count == 2)
            #expect(points.map(\.value).min().map { abs($0 - 1_004) < 0.5 } == true)
        }
    }

    // Twelve hPa lower for six hours at one place, the app closed for one of them.
    @Test func theLineBreaksWhereTheBarometerWasntRead() async throws {
        let midnight = Date(timeIntervalSince1970: 1_797_638_400)
        let home = BarometerService::Coordinate(latitude: 40.71, longitude: -74.01)
        let entries = (-23 ... 0).flatMap { hour -> [PressureHistoryEntry] in
            let time = midnight + Double(hour) * 3_600
            let weather = PressureHistoryEntry.reading(
                PressureReading(pressure: Measurement(value: 1_012, unit: .hectopascals), timestamp: time, source: .weather)
            )
            guard hour != -10 else { return [weather] }
            return [weather, .reading(PressureReading(
                pressure: Measurement(value: (-14 ... -9).contains(hour) ? 990 : 1_002, unit: .hectopascals),
                timestamp: time, source: .barometer, location: home
            ))]
        }
        let interval = DateInterval(start: midnight - 23 * 3_600, end: midnight)
        let charts = await PressureCharts.charting(entries, over: .day, in: interval, unit: .inchesOfMercury, temperatureUnit: .celsius)
        let pressure = try #require(charts.series(in: Locale(identifier: "en_US")).first)

        let sut = try #require(charts.barometerSeries(beside: pressure, by: .asRead, in: Locale(identifier: "en_US")))

        #expect(sut.segments.map(\.count) == [13, 10])
        // 12 hPa, in the person's unit.
        #expect(sut.extremes.map { abs($0.upperBound - $0.lowerBound - 0.3544) < 0.0001 } == true)
        #expect(sut.latest.written == "29.59 inHg")
    }
}
