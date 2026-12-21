import BarometerService
import Foundation
import PressureHistory
import Testing
import TrainingSetModule
@testable import InsightsModule

// An iPhone steady at 1013 hPa and an iPad elsewhere steady at 1000 take turns recording, an hour
// each, half a minute into each minute. Merged into one series, their 13 hPa gap would read as the
// barometer falling or rising past 3 hPa in 3 hours at every hour; worked out only between pressures
// of one device, the 3-hour change is missing, so no hour answers for either event. Timestamps count
// from 2026-12-16 00:00 UTC.
@Suite("InsightsModule: the barometer's device families")
struct BarometerDeviceFamilyExposureTests {
    @Test func twoDevicesAtTwoSteadyPressuresTakingTurnsGiveNoBarometerEvent() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let weather = (0 ... 30).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_015, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather
            ))
        }
        let barometer = (0 ..< 30 * 60).map { minute in
            let isTheIPhones = (minute / 60).isMultiple(of: 2)
            return PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: isTheIPhones ? 1_013 : 1_000, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(minute) * 60 + 30),
                source: .barometer,
                deviceFamily: isTheIPhones ? .iPhone : .iPad
            ))
        }
        let hours = midnight.addingTimeInterval(3 * 3_600) ..< midnight.addingTimeInterval(30 * 3_600)
        let events: [Exposure] = [.barometerPressureFellFast, .barometerPressureRoseFast]
        // Every hour has a barometer pressure, and none answers for either event.
        let expected = [[Bool?]](repeating: [nil, nil], count: 27)

        let examples = try TrainingSet(entries: weather + barometer, migraineStarts: [], hours: hours).examples
        let actual = examples.map { example in events.map { $0.isPresent(in: example.features) } }

        #expect(actual == expected)
        #expect(examples.allSatisfy { $0.features.barometer != nil })
    }
}

// The iPhone alone, read every minute, at home (840 hPa) through 11:59 and on Loveland Pass,
// 77 km west (640 hPa), from 12:00, the weather steady at 1015 hPa: the climb would read as the
// barometer falling 200 hPa in 3 hours; worked out only within one place, no hour answers that it
// fell or rose, and those within one place answer that it didn't.
@Suite("InsightsModule: the barometer's places")
struct BarometerPlaceExposureTests {
    @Test func theIPhoneDrivingUpAMountainGivesNoBarometerEvent() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let weather = (0 ... 30).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_015, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather
            ))
        }
        let barometer = (0 ..< 30 * 60).map { minute in
            let isHome = minute < 12 * 60
            return PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: isHome ? 840 : 640, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(minute) * 60 + 30),
                source: .barometer,
                location: isHome ? Coordinate(latitude: 39.74, longitude: -104.99) : Coordinate(latitude: 39.66, longitude: -105.88),
                deviceFamily: .iPhone
            ))
        }
        let hours = midnight.addingTimeInterval(3 * 3_600) ..< midnight.addingTimeInterval(30 * 3_600)
        let events: [Exposure] = [.barometerPressureFellFast, .barometerPressureRoseFast]
        // Hour 12's level is home's, hour 13's the pass's: the 3-hour change is missing at hours 13
        // to 15, which reach back across the drive, and at hour 3, as midnight has no reading
        // before it, and 0 at every other.
        let expected = (3 ..< 30).map { hour in
            hour == 3 || (13 ... 15).contains(hour) ? [Bool?](repeating: nil, count: 2) : [false, false]
        }

        let examples = try TrainingSet(entries: weather + barometer, migraineStarts: [], hours: hours).examples
        let actual = examples.map { example in events.map { $0.isPresent(in: example.features) } }

        #expect(actual == expected)
    }
}
