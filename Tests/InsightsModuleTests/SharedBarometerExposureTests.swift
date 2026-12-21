import BarometerService
import Foundation
import PressureHistory
import Testing
import TrainingSetModule
@testable import InsightsModule

// An iPad never records its barometer, so the history's barometer series, synced to every device,
// is the iPhone's alone: an iPhone steady at 1013 hPa while an iPad elsewhere reads 1000 leaves a
// series in which the barometer neither fell nor rose 3 hPa in 3 hours at any hour. Timestamps
// count from 2026-12-16 00:00 UTC.
@Suite("InsightsModule: the shared barometer series")
struct SharedBarometerExposureTests {
    @Test func theIPhonesSteadySeriesAloneHasNoBarometerEventAtAnyHour() throws {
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
        let hours = midnight.addingTimeInterval(3 * 3_600) ..< midnight.addingTimeInterval(31 * 3_600)
        let events: [Exposure] = [.barometerPressureFellFast, .barometerPressureRoseFast]
        // Every hour answers for both events, and the answer is no.
        let expected = [[Bool?]](repeating: [false, false], count: 28)

        let examples = try TrainingSet(entries: weather + iPhone, migraineStarts: [], hours: hours).examples
        let actual = examples.map { example in events.map { $0.isPresent(in: example.features) } }

        #expect(actual == expected)
    }
}
