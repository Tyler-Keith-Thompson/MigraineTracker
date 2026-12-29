import Foundation
import SwiftUI
import Testing
import ViewInspector
@testable import AllWeatherChart
@testable import HistoryFeature

// The plot spans 3:30 PM to 9:30 PM UTC on December 15, 2026, as over a history whose first entry was
// logged at 3:30 PM, 360 points wide from 10 points in, so a minute is a point; the moments are an hour
// long, from the hour.
@MainActor
@Suite struct OverlaidChartOverlayTests {
    // The moment holding the first entry starts at 3:00 PM, before the plot does.
    @Test(arguments: [
        (start: -1_800.0, expected: 0.0),
        (start: 0.0, expected: 0.0),
        (start: 1_800.0, expected: 1_800.0),
        (start: 21_600.0, expected: 21_600.0)
    ]) func aMomentsLineStandsAtItsStartOrThePlotsStartWhenThatIsLater(start: Double, expected: Double) {
        let halfPastThree = Date(timeIntervalSince1970: 1_797_348_600)

        let sut = OverlaidChartOverlay(
            plot: OverlaidPlot(weather: [], health: [], domain: halfPastThree ... halfPastThree + 21_600),
            frame: CGRect(x: 10, y: 0, width: 360, height: 200),
            column: 24, forward: [], extremes: nil,
            moment: DateInterval(start: halfPastThree + start, duration: 3_600),
            marked: []
        )

        #expect(sut.ruleTime == halfPastThree + expected)
    }

    @Test func aMomentPastThePlotsEndHasNoLine() {
        let halfPastThree = Date(timeIntervalSince1970: 1_797_348_600)

        let sut = OverlaidChartOverlay(
            plot: OverlaidPlot(weather: [], health: [], domain: halfPastThree ... halfPastThree + 21_600),
            frame: CGRect(x: 10, y: 0, width: 360, height: 200),
            column: 24, forward: [], extremes: nil,
            moment: DateInterval(start: halfPastThree + 21_601, duration: 3_600),
            marked: []
        )

        #expect(sut.ruleTime == nil)
    }

    // The moment from 4:00 PM, 30 points into the plot. An entry in its first minutes moves the line
    // clear of its own; one later in the hour, before it or after it doesn't, and of two the first counts.
    @Test(arguments: [
        (minutes: [], expected: 40.0),
        (minutes: [0], expected: 37),
        (minutes: [2], expected: 39),
        (minutes: [3], expected: 40),
        (minutes: [42], expected: 40),
        (minutes: [-1], expected: 40),
        (minutes: [60], expected: 40),
        (minutes: [2, 1, 30], expected: 38)
    ] as [(minutes: [Double], expected: CGFloat)])
    func theLineLeavesThatOfAnEntryInTheMomentToBeSeen(minutes: [Double], expected: CGFloat) throws {
        let halfPastThree = Date(timeIntervalSince1970: 1_797_348_600)
        let four = halfPastThree + 1_800

        let sut = OverlaidChartOverlay(
            plot: OverlaidPlot(weather: [], health: [], domain: halfPastThree ... halfPastThree + 21_600),
            frame: CGRect(x: 10, y: 0, width: 360, height: 200),
            column: 24, forward: [], extremes: nil,
            moment: DateInterval(start: four, duration: 3_600),
            marked: minutes.map { four + $0 * 60 }
        )
        let actual = try sut.rulePosition(at: #require(sut.ruleTime))

        #expect(actual == expected)
    }

    // The pressure, the temperature and the humidity, each a line across the hour from 3:30 PM, with a
    // moment 30 minutes in.
    @Test(arguments: [
        (forward: [], full: ["Pressure", "Temperature", "Humidity"]),
        (forward: [.weather(.temperature)], full: ["Temperature"]),
        (forward: [.weather(.pressure), .weather(.humidity)], full: ["Pressure", "Humidity"])
    ] as [(forward: Set<OverlaidSeries>, full: [String])])
    func everySeriesBroughtForwardKeepsItsSymbolAndItsDot(forward: Set<OverlaidSeries>, full: [String]) throws {
        let halfPastThree = Date(timeIntervalSince1970: 1_797_348_600)
        let weather = [WeatherSeries.Quantity.pressure, .temperature, .humidity].map { quantity in
            WeatherSeries(
                quantity: quantity, spokenName: "", segments: [[.init(time: halfPastThree, value: 1), .init(time: halfPastThree + 3_600, value: 2)]],
                forecast: [], latest: nil, digits: { "\($0)" }, written: { "\($0)" }, spokenValue: { "\($0)" }, nothingToChart: ""
            )
        }

        let sut = OverlaidChartOverlay(
            plot: OverlaidPlot(weather: weather, health: [], domain: halfPastThree ... halfPastThree + 3_600),
            frame: CGRect(x: 10, y: 0, width: 360, height: 200),
            column: 24, forward: forward, extremes: nil,
            moment: DateInterval(start: halfPastThree + 1_800, duration: 1_800),
            marked: []
        )
        let actualOpacities = try sut.inspect().findAll(ViewType.Image.self).map { try $0.opacity() }
        let actualDots = try sut.crossings(at: #require(sut.ruleTime)).map(\.series.title)

        #expect(actualOpacities == weather.map { full.contains($0.quantity.title) ? 1 : 0.3 })
        #expect(actualDots == full)
    }
}
