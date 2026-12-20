import BarometerService
import Foundation
import PressureHistory
import PressureUnits
import Testing
@testable import PressureTimelineModule

// An hour the weather source answered for twice, its estimate and its settled reading: the lines
// draw the settled one's pressure and temperature, not the mean of the two. 1_797_433_200 is
// 2026-12-16T15:00Z.
@Suite
struct TimelineSupersededTests {
    @Test(arguments: [1_016.0, 1_010.0])
    func thePressureLineDrawsAnHoursSettledReadingAndNotItsEstimate(settledHectopascals: Double) {
        let fifteen = Date(timeIntervalSince1970: 1_797_433_200)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013.0, unit: .hectopascals),
                timestamp: fifteen,
                source: .weather,
                retrievedAt: fifteen.addingTimeInterval(20 * 60)
            )),
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: settledHectopascals, unit: .hectopascals),
                timestamp: fifteen,
                source: .weather,
                retrievedAt: fifteen.addingTimeInterval(65 * 60)
            ))
        ]
        let expected = [settledHectopascals]

        let actual = PressureTimeline(entries: entries, source: .weather, unit: .hectopascals)
            .segments.flatMap(\.points).map(\.pressure.value)

        #expect(actual == expected)
    }

    @Test(arguments: [14.0, 6.0])
    func aConditionLineDrawsAnHoursSettledReadingAndNotItsEstimate(settledCelsius: Double) {
        let fifteen = Date(timeIntervalSince1970: 1_797_433_200)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013.0, unit: .hectopascals),
                timestamp: fifteen,
                source: .weather,
                conditions: WeatherConditions(temperature: Measurement(value: 10, unit: .celsius)),
                retrievedAt: fifteen.addingTimeInterval(20 * 60)
            )),
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013.0, unit: .hectopascals),
                timestamp: fifteen,
                source: .weather,
                conditions: WeatherConditions(temperature: Measurement(value: settledCelsius, unit: .celsius)),
                retrievedAt: fifteen.addingTimeInterval(65 * 60)
            ))
        ]
        let expected = [settledCelsius]

        let actual = ConditionTimeline(entries: entries, condition: .temperature(.celsius)).segments.flatMap(\.points).map(\.value)

        #expect(actual == expected)
    }
}
