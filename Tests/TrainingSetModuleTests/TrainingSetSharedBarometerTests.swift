import BarometerService
import Foundation
import PressureHistory
import Testing
import TrainingSetModule

// An iPad never records its barometer, so the history's barometer series, synced to every device,
// is the iPhone's alone. An iPhone holding steady at 1013 hPa while an iPad elsewhere reads 1000
// leaves one steady series, whose changes are all zero on either device. Timestamps count from
// 2026-12-16 00:00 UTC.
@Suite
struct TrainingSetSharedBarometerTests {
    @Test func theIPhonesSteadySeriesAloneGivesBarometerChangesOfZero() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let weather = (0 ... 30).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_015, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather
            ))
        }
        // The iPhone's first reading of each minute, as Home records it.
        let iPhone = (0 ... 30 * 60).map { minute in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(minute) * 60),
                source: .barometer
            ))
        }
        let hours = midnight.addingTimeInterval(24 * 3_600) ..< midnight.addingTimeInterval(31 * 3_600)
        let expected = [TrainingExample.SeriesFeatures?](
            repeating: TrainingExample.SeriesFeatures(
                level: 1_013,
                rateOfChange: 0,
                threeHourChange: 0,
                sixHourChange: 0,
                twelveHourChange: 0,
                twentyFourHourChange: 0
            ),
            count: 7
        )

        let sut = try TrainingSet(entries: weather + iPhone, migraineStarts: [], hours: hours)

        let actual = sut.examples.map(\.features.barometer)
        #expect(actual == expected)
    }
}
