import Foundation
import SwiftUI
import Testing
@testable import AllWeatherChart
@testable import HistoryFeature

// How each line of all the weather is drawn with none, one or several series brought forward: the
// pressure, the barometer, the temperature and the humidity, in the key's order, with nothing in them.
@MainActor
@Suite struct OverlaidChartMarksTests {
    // The first in the key's order is the one filled, which is drawn last; with Health data alone forward none is.
    @Test(arguments: [
        (forward: [.weather(.humidity)], strong: ["Humidity"]),
        (forward: [.weather(.humidity), .weather(.pressure)], strong: ["Pressure", "Humidity"]),
        (forward: [.weather(.humidity), .weather(.temperature)], strong: ["Temperature", "Humidity"]),
        (forward: [.health(.sleep), .barometer], strong: ["Barometer"]),
        (forward: [.health(.sleep), .health(.heartRateVariability)], strong: [])
    ] as [(forward: Set<OverlaidSeries>, strong: [String])])
    func thoseBroughtForwardAreStrongAndThickAndOneAloneIsFilled(forward: Set<OverlaidSeries>, strong: [String]) {
        let threePM = Date(timeIntervalSince1970: 1_797_346_800)
        let series: [OverlaidSeries] = [.weather(.pressure), .barometer, .weather(.temperature), .weather(.humidity)]

        let sut = OverlaidChartMarks(
            content: OverlaidChartContent(lines: series.map { .init(series: $0, segments: [], forecast: []) }, health: []),
            span: TimelineSpan(
                firstPoint: nil, period: .day, interval: DateInterval(start: threePM, duration: 86_400), firstEntry: nil,
                locale: Locale(identifier: "en_US"), calendar: Calendar(identifier: .gregorian), timeZone: .gmt
            ),
            marks: PainMarks(entries: [], isShown: true, filter: .all, logHoldsOtherKinds: false),
            forward: forward, fillsHeight: false, selection: .constant(nil)
        )
        let looks = series.map { (title: $0.title, color: $0.color, look: sut.look(of: $0)) }

        #expect(looks.filter { $0.look.color == $0.color.opacity(1) }.map(\.title) == strong)
        #expect(looks.filter { $0.look.color == $0.color.opacity(0.2) }.count == series.count - strong.count)
        #expect(looks.filter { $0.look.width == 3 }.map(\.title) == strong)
        #expect(looks.filter(\.look.isFilled).map(\.title) == Array(strong.prefix(1)))
        #expect(strong.isEmpty || sut.linesBackToFront.last?.series.title == strong.first)
        #expect(sut.linesBackToFront.count == series.count)
    }

    @Test func withNoneForwardAllAreAtFullStrengthAndThePressureLeads() {
        let threePM = Date(timeIntervalSince1970: 1_797_346_800)
        let series: [OverlaidSeries] = [.weather(.pressure), .barometer, .weather(.temperature), .weather(.humidity)]

        let sut = OverlaidChartMarks(
            content: OverlaidChartContent(lines: series.map { .init(series: $0, segments: [], forecast: []) }, health: []),
            span: TimelineSpan(
                firstPoint: nil, period: .day, interval: DateInterval(start: threePM, duration: 86_400), firstEntry: nil,
                locale: Locale(identifier: "en_US"), calendar: Calendar(identifier: .gregorian), timeZone: .gmt
            ),
            marks: PainMarks(entries: [], isShown: true, filter: .all, logHoldsOtherKinds: false),
            forward: [], fillsHeight: false, selection: .constant(nil)
        )
        let looks = series.map(sut.look)

        #expect(looks.map(\.color) == series.map { $0.color.opacity(1) })
        #expect(looks.map(\.width) == [3, 1.5, 1.5, 1.5])
        #expect(looks.map(\.isFilled) == [true, false, false, false])
        #expect(sut.linesBackToFront.last?.series == .weather(.pressure))
    }

    // Faded lines, then those brought forward, then the one filled.
    @Test func theLinesBroughtForwardAreDrawnOverTheFadedOnes() {
        let threePM = Date(timeIntervalSince1970: 1_797_346_800)
        let series: [OverlaidSeries] = [.weather(.pressure), .weather(.temperature), .weather(.humidity), .weather(.airQuality)]

        let sut = OverlaidChartMarks(
            content: OverlaidChartContent(lines: series.map { .init(series: $0, segments: [], forecast: []) }, health: []),
            span: TimelineSpan(
                firstPoint: nil, period: .day, interval: DateInterval(start: threePM, duration: 86_400), firstEntry: nil,
                locale: Locale(identifier: "en_US"), calendar: Calendar(identifier: .gregorian), timeZone: .gmt
            ),
            marks: PainMarks(entries: [], isShown: true, filter: .all, logHoldsOtherKinds: false),
            forward: [.weather(.pressure), .weather(.temperature)], fillsHeight: false, selection: .constant(nil)
        )

        #expect(sut.linesBackToFront.map(\.series.title) == ["Humidity", "Air quality", "Temperature", "Pressure"])
    }

    // SwiftUI leaves the chart alone while it is equal to the last, so another pick has to differ.
    @Test func anotherSetOfPicksIsAnotherChart() {
        let threePM = Date(timeIntervalSince1970: 1_797_346_800)
        func marks(_ forward: Set<OverlaidSeries>) -> OverlaidChartMarks {
            OverlaidChartMarks(
                content: OverlaidChartContent(lines: [], health: []),
                span: TimelineSpan(
                    firstPoint: nil, period: .day, interval: DateInterval(start: threePM, duration: 86_400), firstEntry: nil,
                    locale: Locale(identifier: "en_US"), calendar: Calendar(identifier: .gregorian), timeZone: .gmt
                ),
                marks: PainMarks(entries: [], isShown: true, filter: .all, logHoldsOtherKinds: false),
                forward: forward, fillsHeight: false, selection: .constant(nil)
            )
        }

        #expect(marks([.weather(.pressure), .barometer]) == marks([.barometer, .weather(.pressure)]))
        #expect(marks([.weather(.pressure), .barometer]) != marks([.weather(.pressure)]))
    }
}
