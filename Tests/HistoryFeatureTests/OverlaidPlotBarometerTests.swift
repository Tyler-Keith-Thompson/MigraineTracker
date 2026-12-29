import Foundation
import Testing
@testable import AllWeatherChart
@testable import HistoryFeature

// Where the barometer's line stands on the plot of all the weather: on the pressure's scale. Midnight is
// the start of Saturday, December 19, 2026, in UTC, and the times are hours after it. The weather's part of
// the plot runs from 0.06 to 1.
@Suite struct OverlaidPlotBarometerTests {
    // The pressure from 1000 to 1010, and the barometer from 995: 15 hPa share the height, and the
    // pressure's own low is written where it stands, a third of the way up.
    @Test func thePressuresScaleOpensToHoldTheBarometer() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_638_400)
        let pressure = WeatherSeries(
            quantity: .pressure, spokenName: "Pressure",
            segments: [[.init(time: midnight, value: 1_000), .init(time: midnight + 3_600, value: 1_010)]],
            forecast: [], latest: nil, digits: { "\($0)" }, written: { "\($0)" }, spokenValue: { "\($0)" }, nothingToChart: ""
        )
        let barometer = BarometerSeries(
            segments: [[.init(time: midnight, value: 1_000, reading: 900), .init(time: midnight + 3_600, value: 995, reading: 895)]],
            latest: .init(written: "895", spoken: "895", interval: DateInterval(start: midnight + 3_600, duration: 3_600)),
            latestDigits: "895",
            written: { "\($0)" }, spokenValue: { "\($0)" }
        )

        let sut = OverlaidPlot(weather: [pressure], barometer: barometer, health: [], domain: midnight ... midnight + 3_600)

        let third = 0.06 + 0.94 / 3
        #expect(sut.drawn == [.weather(.pressure), .barometer])
        #expect(sut.extremes(of: .weather(.pressure)) == 1_000 ... 1_010)
        #expect(sut.extremes(of: .barometer) == 895 ... 900)
        #expect(abs(sut.height(of: 1_000, in: .weather(.pressure)) - third) < 0.0001)
        #expect(sut.height(of: 1_000, in: .barometer) == sut.height(of: 1_000, in: .weather(.pressure)))
        #expect(abs(sut.height(of: 995, in: .barometer) - 0.06) < 0.0001)
        #expect(abs(sut.figureHeights(of: .weather(.pressure)).lowerBound - third) < 0.0001)
        #expect(abs(sut.figureHeights(of: .weather(.pressure)).upperBound - 1) < 0.0001)
        #expect(abs(sut.figureHeights(of: .barometer).lowerBound - 0.06) < 0.0001)
        #expect(sut.ends[.barometer].map { abs($0 - 0.06) < 0.0001 } == true)
        // Half an hour in, halfway down its line.
        #expect(sut.crossings(at: midnight + 1_800)[.barometer].map { abs($0 - (0.06 + 0.94 / 6)) < 0.0001 } == true)
        #expect(OverlaidChartContent(sut).lines.map(\.series) == [.weather(.pressure), .barometer])
    }

    // 1000 to 1010 and 20 at most: 5 under and 5 over fit whole, 30 under leaves 10, and 30 each way 5 and 5.
    // A pressure of 30 hPa keeps half: 30 more. One the barometer stays within keeps its own scale.
    @Test(arguments: [
        (pressure: 1_000.0 ... 1_010, barometer: 995.0 ... 1_015, expected: 995.0 ... 1_015),
        (1_000 ... 1_010, 970 ... 1_005, 990 ... 1_010),
        (1_000 ... 1_010, 970 ... 1_040, 995 ... 1_015),
        (980 ... 1_010, 800 ... 1_010, 950 ... 1_010),
        (1_000 ... 1_010, 1_002 ... 1_008, 1_000 ... 1_010),
        (1_000 ... 1_000, 994 ... 1_000, 994 ... 1_000)
    ])
    func theScaleOpensOnlySoFar(pressure: ClosedRange<Double>, barometer: ClosedRange<Double>, expected: ClosedRange<Double>) {
        let sut = OverlaidPlot.scale(of: pressure, holding: barometer, widest: 20)

        #expect(sut == expected)
    }

    // Up through the top between the first two points and back between the last two, a point each hour.
    @Test func aLineThatLeavesTheScaleIsCutWhereItCrossesTheEdge() {
        let midnight = Date(timeIntervalSince1970: 1_797_638_400)
        let points = [0.5, 1.5, 3, 0.5, -0.5].enumerated().map { TimelinePoint(time: midnight + Double($0) * 3_600, value: $1) }

        let sut = points.cut(to: 0 ... 1)

        #expect(sut.map { $0.map(\.value) } == [[0.5, 1], [1, 0.5, 0]])
        #expect(sut.map { $0.map { $0.time.timeIntervalSince(midnight) } } == [[0, 1_800], [10_080, 10_800, 12_600]])
        #expect([TimelinePoint(time: midnight, value: 2)].cut(to: 0 ... 1).isEmpty)
        #expect([TimelinePoint(time: midnight, value: 1)].cut(to: 0 ... 1).map(\.count) == [1])
    }

    // The lowest point is at a height whose readings are higher: no figure would be true of both.
    @Test func theLowAndHighAreWrittenOnlyWhereTheyAreTheLinesOwn() {
        let midnight = Date(timeIntervalSince1970: 1_797_638_400)
        let oneHeight: [[BarometerSeries.Point]] = [[
            .init(time: midnight, value: 995, reading: 895), .init(time: midnight + 3_600, value: 1_000, reading: 900)
        ]]
        let another: [[BarometerSeries.Point]] = [[.init(time: midnight + 7_200, value: 998, reading: 850)]]
        func series(_ segments: [[BarometerSeries.Point]]) -> BarometerSeries {
            BarometerSeries(
                segments: segments,
                latest: .init(written: "", spoken: "", interval: DateInterval(start: midnight, duration: 3_600)),
                latestDigits: "",
                written: { "\($0)" }, spokenValue: { "\($0)" }
            )
        }

        #expect(series(oneHeight).readings == 895 ... 900)
        #expect(series(oneHeight + another).readings == nil)
    }
}
