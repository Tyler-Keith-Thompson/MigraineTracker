import BarometerService
import Foundation
import Testing
@testable import PressureTrend

// An hour the weather source answered for twice, its estimate and its settled reading: the settled
// one is the hour's pressure, not the median of the two. 1_797_433_200 is 2026-12-16T15:00Z.
@Suite
struct PressureTendencySupersededTests {
    @Test(arguments: [1_014.25, 1_011.5])
    func anHoursSettledReadingCountsAndItsEstimateDoesNot(settledHectopascals: Double) {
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
        let expected = Measurement(value: settledHectopascals - 1_012.0, unit: UnitPressure.hectopascals)

        let actual = PressureTendency(readings: readings, at: fifteen.addingTimeInterval(25 * 60)).threeHourChange

        #expect(actual == expected)
    }
}
