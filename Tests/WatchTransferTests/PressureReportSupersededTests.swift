import BarometerService
import Foundation
import PressureUnits
import Testing
@testable import WatchTransfer

// The newest hour the weather source answered for twice, its estimate and its settled reading: the
// watch is sent the settled one, higher or lower, and the change from it. 1_797_433_200 is
// 2026-12-16T15:00Z.
@Suite
struct PressureReportSupersededTests {
    @Test(arguments: [1_014.25, 1_011.5])
    func theReportTakesTheNewestHoursSettledReadingOverItsEstimate(settledHectopascals: Double) throws {
        let fifteen = Date(timeIntervalSince1970: 1_797_433_200)
        let readings = [
            PressureReading(
                pressure: Measurement(value: 1_012.0, unit: .hectopascals),
                timestamp: fifteen.addingTimeInterval(-3 * 3_600),
                source: .weather
            ),
            PressureReading(
                pressure: Measurement(value: 1_013.0, unit: .hectopascals),
                timestamp: fifteen,
                source: .weather,
                retrievedAt: fifteen.addingTimeInterval(20 * 60)
            ),
            PressureReading(
                pressure: Measurement(value: settledHectopascals, unit: .hectopascals),
                timestamp: fifteen,
                source: .weather,
                retrievedAt: fifteen.addingTimeInterval(65 * 60)
            )
        ]
        let expected = PressureReport(
            pressure: Measurement(value: settledHectopascals, unit: .hectopascals),
            timestamp: fifteen,
            threeHourChange: Measurement(value: settledHectopascals - 1_012.0, unit: .hectopascals),
            unit: .hectopascals
        )

        let actual = try #require(PressureReport(readings: readings, unit: .hectopascals))

        #expect(actual == expected)
    }
}
