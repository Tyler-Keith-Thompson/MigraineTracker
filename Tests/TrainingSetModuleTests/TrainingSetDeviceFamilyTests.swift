import BarometerService
import Foundation
import Generators
import MigraineTrackerTestSupport
import PressureHistory
import PropertyBased
import Sampling
import Testing
import TrainingSetModule

// The barometer's series is merged from an iPhone and an iPad, which may be in two places: an
// iPhone holding steady at 1013 hPa while an iPad elsewhere holds steady at 1000. A change between
// the two would be the gap between the places, never the weather, so the barometer's changes are
// worked out only between pressures of one device family, and an hour's pressure is the iPhone's
// whenever it recorded in the five minutes before. Timestamps count from 2026-12-16 00:00 UTC.
@Suite("TrainingSetModule: the barometer's device families")
struct TrainingSetDeviceFamilyTests {
    // Each minute, one device records: the iPhone the even ones, the iPad the odd ones. Each hour's
    // window holds both, so every hour is the iPhone's, and every change is zero.
    @Test func devicesTakingTurnsEachMinuteGiveTheIPhonesSteadyPressureAndChangesOfZero() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let weather = (0 ... 30).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_015, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather
            ))
        }
        let barometer = (0 ... 30 * 60).map { minute in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: minute.isMultiple(of: 2) ? 1_013 : 1_000, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(minute) * 60),
                source: .barometer,
                deviceFamily: minute.isMultiple(of: 2) ? .iPhone : .iPad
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

        let sut = try TrainingSet(entries: weather + barometer, migraineStarts: [], hours: hours)

        let actual = sut.examples.map(\.features.barometer)
        #expect(actual == expected)
    }

    // Each hour, one device records, half a minute into each minute: the iPhone the even hours, the
    // iPad the odd ones. An hour's pressure comes from the minutes before it, the hour before's
    // device, so the hours alternate between the two: the changes
    // over 1 and 3 hours reach the other device and are missing; those over 6, 12 and 24 reach the
    // same one, and are zero.
    @Test func devicesTakingTurnsEachHourGiveNoChangeBetweenThem() throws {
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
        let hours = midnight.addingTimeInterval(24 * 3_600) ..< midnight.addingTimeInterval(30 * 3_600)
        // Hour 24's pressure is from hour 23's minutes, the iPad's; hour 25's the iPhone's.
        let expected = (24 ..< 30).map { hour in
            TrainingExample.SeriesFeatures?(TrainingExample.SeriesFeatures(
                level: hour.isMultiple(of: 2) ? 1_000 : 1_013,
                rateOfChange: nil,
                threeHourChange: nil,
                sixHourChange: 0,
                twelveHourChange: 0,
                twentyFourHourChange: hour == 24 ? nil : 0
            ))
        }

        let sut = try TrainingSet(entries: weather + barometer, migraineStarts: [], hours: hours)

        let actual = sut.examples.map(\.features.barometer)
        #expect(actual == expected)
    }

    // At 00:59 the iPad read 1000 hPa and at 00:56 the iPhone 1013: the 01:00 pressure is the
    // iPhone's, though the iPad's came later. With the iPad's alone it is the iPad's.
    @Test(arguments: [(withIPhone: true, expected: 1_013.0), (withIPhone: false, expected: 1_000.0)])
    func anHoursPressureIsTheIPhonesInItsFiveMinutesWheneverTaken(withIPhone: Bool, expected: Double) throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let weather = PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_015, unit: .hectopascals),
            timestamp: midnight.addingTimeInterval(3_600),
            source: .weather
        ))
        let iPad = PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_000, unit: .hectopascals),
            timestamp: midnight.addingTimeInterval(59 * 60),
            source: .barometer,
            deviceFamily: .iPad
        ))
        let iPhone = PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_013, unit: .hectopascals),
            timestamp: midnight.addingTimeInterval(56 * 60),
            source: .barometer,
            deviceFamily: .iPhone
        ))
        let hours = midnight.addingTimeInterval(3_600) ..< midnight.addingTimeInterval(7_200)

        let sut = try TrainingSet(entries: [weather, iPad] + (withIPhone ? [iPhone] : []), migraineStarts: [], hours: hours)

        let actual = sut.examples.map { $0.features.barometer?.level }
        #expect(actual == [expected])
    }

    // An hour the history summed up carries its family too: the iPad's summary of 23:00 and the
    // iPhone's reading at 00:00 give no change over the hour.
    @Test func aSummaryOfTheIPadsAndAnIPhoneReadingGiveNoChange() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let weather = PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_015, unit: .hectopascals),
            timestamp: midnight,
            source: .weather
        ))
        let iPadHour = PressureHistoryEntry.hourly(HourlyPressure(
            start: midnight.addingTimeInterval(-7_200),
            mean: Measurement(value: 1_000, unit: .hectopascals),
            minimum: Measurement(value: 1_000, unit: .hectopascals),
            maximum: Measurement(value: 1_000, unit: .hectopascals),
            count: 60,
            source: .barometer,
            location: nil,
            deviceFamily: .iPad
        ))
        let iPhone = PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_013, unit: .hectopascals),
            timestamp: midnight,
            source: .barometer,
            deviceFamily: .iPhone
        ))
        let hours = midnight ..< midnight.addingTimeInterval(3_600)
        let expected = [TrainingExample.SeriesFeatures?(TrainingExample.SeriesFeatures(
            level: 1_013,
            rateOfChange: nil,
            threeHourChange: nil,
            sixHourChange: nil,
            twelveHourChange: nil,
            twentyFourHourChange: nil
        ))]

        let sut = try TrainingSet(entries: [weather, iPadHour, iPhone], migraineStarts: [], hours: hours)

        let actual = sut.examples.map(\.features.barometer)
        #expect(actual == expected)
    }

    // A naive reference over barometer readings of both families on any second of a day, with the
    // weather on every hour: an iPad reading goes when an iPhone reading shares its minute; an hour's
    // pressure is the iPhone's latest in the five minutes before it when there is one, else the
    // iPad's latest, the lowest of a moment; and a change is worked out only between two hours of one
    // family.
    @Test("The barometer's levels and changes match a naive reference over two families", .tags(.randomized))
    func barometerFeaturesMatchTheNaiveFamilyReference() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let midnight = 1_797_379_200
            let weather = (0 ... 26).map { hour in
                PressureHistoryEntry.reading(PressureReading(
                    pressure: Measurement(value: 1_015, unit: .hectopascals),
                    timestamp: Date(timeIntervalSince1970: Double(midnight + hour * 3_600)),
                    source: .weather
                ))
            }
            let readings = (0 ..< generator.integer(in: 0 ... 120)).map { _ in
                let hour = generator.integer(in: 0 ... 26)
                return PressureReading(
                    pressure: Measurement(value: Double(generator.integer(in: 990 ... 1_020)), unit: .hectopascals),
                    timestamp: Date(timeIntervalSince1970: Double(midnight + hour * 3_600 - generator.integer(in: 0 ... 400))),
                    source: .barometer,
                    deviceFamily: generator.bernoulli(0.5) ? .iPhone : .iPad
                )
            }
            func minute(_ reading: PressureReading) -> Int {
                Int((reading.timestamp.timeIntervalSince1970 / 60).rounded(.down))
            }
            let iPhoneMinutes = Set(readings.filter { $0.deviceFamily == .iPhone }.map(minute))
            let kept = readings.filter { $0.deviceFamily == .iPhone || !iPhoneMinutes.contains(minute($0)) }
            func level(at hour: Int) -> (Double, DeviceFamily?)? {
                let time = Double(midnight + hour * 3_600)
                let window = kept.filter { $0.timestamp.timeIntervalSince1970 <= time && time - $0.timestamp.timeIntervalSince1970 <= 300 }
                let family: DeviceFamily = window.contains { $0.deviceFamily == .iPhone } ? .iPhone : .iPad
                let ofFamily = window.filter { $0.deviceFamily == family }
                guard let latest = ofFamily.map(\.timestamp).max() else { return nil }
                let lowest = ofFamily.filter { $0.timestamp == latest }.map { $0.pressure.converted(to: .hectopascals).value }.min()
                return lowest.map { ($0, family) }
            }
            func change(at hour: Int, since hours: Int) -> Double? {
                guard let now = level(at: hour), let then = level(at: hour - hours), now.1 == then.1 else { return nil }
                return now.0 - then.0
            }
            let expected = (24 ... 26).map { hour in
                level(at: hour).map { now in
                    TrainingExample.SeriesFeatures(
                        level: now.0,
                        rateOfChange: change(at: hour, since: 1),
                        threeHourChange: change(at: hour, since: 3),
                        sixHourChange: change(at: hour, since: 6),
                        twelveHourChange: change(at: hour, since: 12),
                        twentyFourHourChange: change(at: hour, since: 24)
                    )
                }
            }
            let hours = Date(timeIntervalSince1970: Double(midnight + 24 * 3_600)) ..< Date(timeIntervalSince1970: Double(midnight + 27 * 3_600))

            let sut = try TrainingSet(
                entries: weather + generator.shuffled(readings).map(PressureHistoryEntry.reading),
                migraineStarts: [],
                hours: hours
            )

            #expect(sut.examples.map(\.features.barometer) == expected, "seed \(seed)")
        }
    }
}
