import BarometerService
import Foundation
import PressureUnits
import Testing
@testable import PressureHistogramModule

// An hour the weather source answered for twice, its estimate and its settled reading: the settled
// one is counted, higher or lower. 1_797_433_200 is 2026-12-16T15:00Z.
@Suite
struct PressureHistogramSupersededTests {
    @Test(arguments: [(1_016.0, 1_016.0), (1_010.0, 1_010.0)])
    func anHoursSettledReadingIsCountedAndItsEstimateIsNot(settledHectopascals: Double, expectedBucket: Double) {
        let fifteen = Date(timeIntervalSince1970: 1_797_433_200)
        let readings = [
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
        let expected = [PressureHistogram.Bucket(
            lowerBound: Measurement(value: expectedBucket, unit: .hectopascals),
            upperBound: Measurement(value: expectedBucket + 1, unit: .hectopascals),
            count: 1
        )]

        let actual = PressureHistogram(readings: readings, source: .weather, unit: .hectopascals).buckets

        #expect(actual == expected)
    }
}
