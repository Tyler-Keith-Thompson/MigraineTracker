import Foundation
import Testing
@testable import AllWeatherChart
@testable import HistoryFeature

// A plot 200 points wide from 10 points into its chart, over the day from midnight on December 19, 2026, UTC.
@Suite struct ChartPlotTests {
    @Test(arguments: [(0.0, 10.0), (6, 60), (12, 110), (24, 210), (36, 310), (-12, -90)])
    func aMomentStandsAcrossThePlotByItsTimePastEitherEdgeToo(hour: Double, expected: Double) throws {
        let midnight = Date(timeIntervalSince1970: 1_797_638_400)

        let sut = ChartPlot(
            frame: CGRect(x: 10, y: 5, width: 200, height: 100), domain: midnight ... midnight + 86_400, selected: midnight + hour * 3_600
        )

        #expect(abs(try #require(sut.selection) - expected) < 0.0001)
    }

    @Test func noMomentHasNoRule() {
        let midnight = Date(timeIntervalSince1970: 1_797_638_400)

        let sut = ChartPlot(frame: CGRect(x: 10, y: 5, width: 200, height: 100), domain: midnight ... midnight + 86_400, selected: nil)

        #expect(sut.selection == nil)
    }

    @Test func aPlotOfOneInstantHasTheRuleAtItsLeadingEdge() {
        let midnight = Date(timeIntervalSince1970: 1_797_638_400)

        let sut = ChartPlot(frame: CGRect(x: 10, y: 5, width: 200, height: 100), domain: midnight ... midnight, selected: midnight)

        #expect(sut.selection == 10)
    }

    @Test(arguments: [(10.0, 0.0), (60, 6), (110, 12), (210, 24), (310, 24), (-90, 0)])
    func aPlaceAcrossThePlotIsItsTimeHeldToThePlot(position: Double, expectedHour: Double) {
        let midnight = Date(timeIntervalSince1970: 1_797_638_400)
        let domain = midnight ... midnight + 86_400

        let sut = ChartPlot(frame: CGRect(x: 10, y: 5, width: 200, height: 100), domain: domain, selected: nil)

        #expect(sut.time(at: position, in: domain) == midnight + expectedHour * 3_600)
    }

    @Test func aPlotWithNoWidthIsItsFirstTimeEverywhere() {
        let midnight = Date(timeIntervalSince1970: 1_797_638_400)
        let domain = midnight ... midnight + 86_400

        let sut = ChartPlot(frame: CGRect(x: 10, y: 5, width: 0, height: 100), domain: domain, selected: nil)

        #expect(sut.time(at: 60, in: domain) == midnight)
    }
}
