import BarometerService
import Foundation
import Testing
@testable import MigraineRiskService

// No notification reads the forecast past a day: its later hours are much less reliable.
@Suite
struct HistoryReadsForecastHorizonTests {
    @Test func theForecastIsReadThroughTwentyFourHoursAfterNowAndNoFurther() {
        let now = Date(timeIntervalSince1970: 1_797_379_200 + 20 * 60)
        let readings = (1 ... 48).map { hour in
            PressureReading(
                pressure: Measurement(value: 1_010, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_379_200 + Double(hour) * 3_600),
                source: .forecast
            )
        }
        let expected = Array(readings.prefix(24))

        let actual = HistoryReads.withinHorizon(readings, of: now)

        #expect(actual == expected)
    }

    @Test func anHourExactlyADayAheadIsRead() {
        let now = Date(timeIntervalSince1970: 1_797_379_200)
        let reading = PressureReading(
            pressure: Measurement(value: 1_010, unit: .hectopascals),
            timestamp: now.addingTimeInterval(24 * 3_600),
            source: .forecast
        )

        let actual = HistoryReads.withinHorizon([reading], of: now)

        #expect(actual == [reading])
    }

    @Test func noForecastReadsAsNone() {
        let actual = HistoryReads.withinHorizon([], of: Date(timeIntervalSince1970: 1_797_379_200))

        #expect(actual.isEmpty)
    }
}
