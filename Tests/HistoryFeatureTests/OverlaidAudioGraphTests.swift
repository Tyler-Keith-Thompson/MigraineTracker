import Accessibility
import Foundation
import Testing
@testable import AllWeatherChart
@testable import HistoryFeature

@MainActor
@Suite struct OverlaidAudioGraphTests {
    // A line and a run of nights over the same times: each keeps its name, whether its points join, and
    // each point its height on the plot and its real value in words.
    @Test func eachSeriesPlaysAtItsHeightOnThePlotAndSaysItsRealValues() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_638_400)
        let utc = try #require(TimeZone(identifier: "UTC"))
        let style = Date.FormatStyle(date: .omitted, time: .omitted, locale: Locale(identifier: "en_US"), timeZone: utc)
        let start = midnight.timeIntervalSinceReferenceDate

        let sut = OverlaidAudioGraph(
            series: [
                .init(name: "Temperature", isContinuous: true, points: [
                    .init(time: midnight, height: 0.33, spoken: "40 degrees Fahrenheit"),
                    .init(time: midnight + 86_400, height: 1, spoken: "60 degrees Fahrenheit")
                ]),
                .init(name: "Sleep", isContinuous: false, points: [.init(time: midnight, height: 0.17, spoken: "8 hours")])
            ],
            title: "All weather over time, the past week", summary: "Temperature: from 40 to 60.", timeStyle: style.month(.abbreviated).day()
        )
        let actual = sut.makeChartDescriptor()
        let axis = try #require(actual.xAxis as? AXNumericDataAxisDescriptor)

        #expect(actual.title == "All weather over time, the past week")
        #expect(actual.summary == "Temperature: from 40 to 60.")
        #expect(actual.series.map(\.name) == ["Temperature", "Sleep"])
        #expect(actual.series.map(\.isContinuous) == [true, false])
        #expect(actual.series.map { $0.dataPoints.map { $0.yValue?.__number } } == [[0.33, 1], [0.17]])
        #expect(actual.series.map { $0.dataPoints.map(\.label) } == [["40 degrees Fahrenheit", "60 degrees Fahrenheit"], ["8 hours"]])
        #expect(axis.range == start ... start + 86_400)
        #expect(axis.valueDescriptionProvider(start) == "Dec 19")
        #expect(actual.yAxis?.range == 0 ... 1)
    }
}
