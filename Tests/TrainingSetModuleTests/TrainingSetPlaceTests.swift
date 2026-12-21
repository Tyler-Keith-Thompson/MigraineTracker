import BarometerService
import Foundation
import Generators
import MigraineTrackerTestSupport
import PressureHistory
import PropertyBased
import Sampling
import Testing
import TrainingSetModule

// A barometer reads the air at its height, so its changes count only within one place: two
// locations within 2 km, or either unknown, as an unlocated reading can't show a move. Home is 39.74, -104.99, where the iPhone reads 840 hPa;
// Loveland Pass, 39.66, -105.88, 77 km west, is where it reads 640. The weather holds 1015 hPa on
// every hour throughout. Timestamps count from 2026-12-16 00:00 UTC.
@Suite("TrainingSetModule: the barometer's places")
struct TrainingSetPlaceTests {
    // The iPhone alone, read every minute: at home through 11:59, on the pass from 12:00. Every
    // change within one place is 0; every one that reaches across the drive is missing, never the
    // climb's 200 hPa.
    @Test func theIPhoneDrivingUpAMountainGivesNoChangeAcrossTheDrive() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let home = Coordinate(latitude: 39.74, longitude: -104.99)
        let pass = Coordinate(latitude: 39.66, longitude: -105.88)
        let weather = (0 ... 40).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_015, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather
            ))
        }
        let barometer = (0 ..< 40 * 60).map { minute in
            let isHome = minute < 12 * 60
            return PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: isHome ? 840 : 640, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(minute) * 60 + 30),
                source: .barometer,
                location: isHome ? home : pass,
                deviceFamily: .iPhone
            ))
        }
        let hours = midnight.addingTimeInterval(24 * 3_600) ..< midnight.addingTimeInterval(37 * 3_600)
        // An hour's level is from the minutes before it: hour 12's is home's 11:59, hour 13's the
        // pass's. So at hour h, a change over k hours is 0 when h - k is 13 or later, else missing.
        let expected = (24 ..< 37).map { hour in
            TrainingExample.SeriesFeatures?(TrainingExample.SeriesFeatures(
                level: 640,
                rateOfChange: 0,
                threeHourChange: 0,
                sixHourChange: 0,
                twelveHourChange: hour - 12 >= 13 ? 0 : nil,
                twentyFourHourChange: hour - 24 >= 13 ? 0 : nil
            ))
        }

        let sut = try TrainingSet(entries: weather + barometer, migraineStarts: [], hours: hours)

        let actual = sut.examples.map(\.features.barometer)
        #expect(actual == expected)
    }

    // The same climb with one end's place unknown, or both: the change reaches across, as nothing
    // shows the iPhone moved. Only with both ends located does it break (the drive above).
    @Test(arguments: [(locatedAtHome: false, locatedOnThePass: false), (true, false), (false, true)])
    func aChangeIsComparedWhenEitherPlaceIsUnknown(locatedAtHome: Bool, locatedOnThePass: Bool) throws {
        let expected: Double? = -200
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let weather = PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_015, unit: .hectopascals),
            timestamp: midnight.addingTimeInterval(5 * 3_600),
            source: .weather
        ))
        let atHome = PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 840, unit: .hectopascals),
            timestamp: midnight.addingTimeInterval(2 * 3_600 - 30),
            source: .barometer,
            location: locatedAtHome ? Coordinate(latitude: 39.74, longitude: -104.99) : nil,
            deviceFamily: .iPhone
        ))
        let onThePass = PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 640, unit: .hectopascals),
            timestamp: midnight.addingTimeInterval(5 * 3_600 - 30),
            source: .barometer,
            location: locatedOnThePass ? Coordinate(latitude: 39.66, longitude: -105.88) : nil,
            deviceFamily: .iPhone
        ))
        let hours = midnight.addingTimeInterval(5 * 3_600) ..< midnight.addingTimeInterval(6 * 3_600)

        let sut = try TrainingSet(entries: [weather, atHome, onThePass], migraineStarts: [], hours: hours)

        let actual = sut.examples.map { $0.features.barometer?.threeHourChange }
        #expect(actual == [expected])
    }

    // A stationary iPhone, read every minute at home, falling 1 hPa an hour: each change is the
    // same with its location as without.
    @Test func aStationaryIPhonesChangesAreTheSameWithItsLocationAsWithout() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let weather = (0 ... 30).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_015, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather
            ))
        }
        func barometer(at location: Coordinate?) -> [PressureHistoryEntry] {
            (0 ..< 30 * 60).map { minute in
                PressureHistoryEntry.reading(PressureReading(
                    pressure: Measurement(value: 840 - Double(minute) / 60, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(Double(minute) * 60 + 30),
                    source: .barometer,
                    location: location,
                    deviceFamily: .iPhone
                ))
            }
        }
        let hours = midnight.addingTimeInterval(24 * 3_600) ..< midnight.addingTimeInterval(30 * 3_600)
        // The barometer's features alone: the travel features read the locations too.
        let expected = try TrainingSet(entries: weather + barometer(at: nil), migraineStarts: [], hours: hours).examples.map(\.features.barometer)
        let expectedThreeHourChange = -3.0

        let sut = try TrainingSet(entries: weather + barometer(at: Coordinate(latitude: 39.74, longitude: -104.99)), migraineStarts: [], hours: hours)

        #expect(sut.examples.map(\.features.barometer) == expected)
        #expect(sut.examples.allSatisfy { abs(($0.features.barometer?.threeHourChange ?? 0) - expectedThreeHourChange) < 1e-9 })
    }

    // A stationary person: the iPhone reads at home, located, on the even minutes of 00:00 to 19:59
    // and from 26:00, and the watch, unlocated, on every odd minute, falling 1 hPa an hour. A watch
    // reading more than an hour from the iPhone's fixes has no place, and is compared with the
    // located ones all the same: every change is as with no location at all, and each 3-hour change
    // is the fall's -3.
    @Test func aStationaryIPhoneAndAnUnlocatedWatchAreComparedAcrossTheirReadings() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let weather = (0 ... 30).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_015, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather
            ))
        }
        func barometer(locatingTheIPhone: Bool) -> [PressureHistoryEntry] {
            (0 ..< 30 * 60).compactMap { minute in
                let isTheIPhones = minute.isMultiple(of: 2)
                guard !isTheIPhones || minute < 20 * 60 || minute >= 26 * 60 else { return nil }
                return PressureHistoryEntry.reading(PressureReading(
                    pressure: Measurement(value: 840 - Double(minute) / 60, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(Double(minute) * 60 + 30),
                    source: .barometer,
                    location: isTheIPhones && locatingTheIPhone ? Coordinate(latitude: 39.74, longitude: -104.99) : nil,
                    deviceFamily: .iPhone
                ))
            }
        }
        let hours = midnight.addingTimeInterval(20 * 3_600) ..< midnight.addingTimeInterval(30 * 3_600)
        let expected = try TrainingSet(entries: weather + barometer(locatingTheIPhone: false), migraineStarts: [], hours: hours)
            .examples.map(\.features.barometer)
        let expectedThreeHourChange = -3.0

        let sut = try TrainingSet(entries: weather + barometer(locatingTheIPhone: true), migraineStarts: [], hours: hours)

        #expect(sut.examples.map(\.features.barometer) == expected)
        #expect(sut.examples.count == 10)
        #expect(sut.examples.allSatisfy { abs(($0.features.barometer?.threeHourChange ?? 0) - expectedThreeHourChange) < 1e-9 })
    }

    // Two readings three hours apart, the later `kilometers` north of the earlier: one place within
    // 2 km, two past it.
    @Test(arguments: [(kilometers: 1.9, expected: Optional(-1.0)), (kilometers: 2.0, expected: -1.0), (kilometers: 2.1, expected: nil)])
    func aChangeCountsWithinTwoKilometers(kilometers: Double, expected: Double?) throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let weather = PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_015, unit: .hectopascals),
            timestamp: midnight.addingTimeInterval(5 * 3_600),
            source: .weather
        ))
        let before = PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 841, unit: .hectopascals),
            timestamp: midnight.addingTimeInterval(2 * 3_600),
            source: .barometer,
            location: Coordinate(latitude: 39.74, longitude: -104.99),
            deviceFamily: .iPhone
        ))
        // 0.999 999 of the distance, so a rounding of the degrees doesn't carry 2 km past 2.
        let now = PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 840, unit: .hectopascals),
            timestamp: midnight.addingTimeInterval(5 * 3_600),
            source: .barometer,
            location: Coordinate(latitude: 39.74 + kilometers * 0.999_999 / 111.195_08, longitude: -104.99),
            deviceFamily: .iPhone
        ))
        let hours = midnight.addingTimeInterval(5 * 3_600) ..< midnight.addingTimeInterval(6 * 3_600)

        let sut = try TrainingSet(entries: [weather, before, now], migraineStarts: [], hours: hours)

        let actual = sut.examples.map { $0.features.barometer?.threeHourChange }
        #expect(actual == [expected])
    }

    // The watch's readings carry no location and join the iPhone's: each takes the iPhone's nearest
    // fix within the hour, so a watch reading at home, after the iPhone's at home, counts there.
    @Test func aReadingWithoutALocationTakesItsDevicesNearestPlace() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let home = Coordinate(latitude: 39.74, longitude: -104.99)
        let weather = PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_015, unit: .hectopascals),
            timestamp: midnight.addingTimeInterval(5 * 3_600),
            source: .weather
        ))
        let iPhoneBefore = PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 841, unit: .hectopascals),
            timestamp: midnight.addingTimeInterval(2 * 3_600),
            source: .barometer,
            location: home,
            deviceFamily: .iPhone
        ))
        let iPhoneLater = PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 840.5, unit: .hectopascals),
            timestamp: midnight.addingTimeInterval(4 * 3_600 + 1_800),
            source: .barometer,
            location: home,
            deviceFamily: .iPhone
        ))
        let watch = PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 840, unit: .hectopascals),
            timestamp: midnight.addingTimeInterval(5 * 3_600),
            source: .barometer
        ))
        let hours = midnight.addingTimeInterval(5 * 3_600) ..< midnight.addingTimeInterval(6 * 3_600)
        let expected: [Double?] = [-1]

        let sut = try TrainingSet(entries: [weather, iPhoneBefore, iPhoneLater, watch], migraineStarts: [], hours: hours)

        let actual = sut.examples.map { $0.features.barometer?.threeHourChange }
        #expect(actual == expected)
    }

    // The weather's sea-level pressure is corrected for height, so its changes reach across a
    // journey: each hour's reading at the place the fill asked, home until 02:00 and the pass from
    // 03:00, falling 1 hPa an hour, gives the 3-hour change of -3 at 05:00 all the same.
    @Test func theWeathersChangesReachAcrossAJourney() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let weather = (0 ... 5).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_015 - Double(hour), unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather,
                location: hour < 3 ? Coordinate(latitude: 39.74, longitude: -104.99) : Coordinate(latitude: 39.66, longitude: -105.88)
            ))
        }
        let hours = midnight.addingTimeInterval(5 * 3_600) ..< midnight.addingTimeInterval(6 * 3_600)
        let expected: [Double?] = [-3]

        let sut = try TrainingSet(entries: weather, migraineStarts: [], hours: hours)

        let actual = sut.examples.map(\.features.weather.threeHourChange)
        #expect(actual == expected)
    }

    // A naive reference over barometer readings of both families at random places (home, 1.9 km
    // or 2.3 km north, 77 km away, unknown) with the weather on every hour: an iPad reading goes for
    // an iPhone reading of its minute; each unlocated reading takes its family's nearest located
    // reading within the hour (the earlier of a tie); an hour's pressure is the iPhone's latest in
    // the five minutes before it when there is one, else the iPad's, the lowest of a moment; and a
    // change counts only between two hours of one family at one place (either unknown, or both
    // known and within 2 km).
    @Test("The barometer's changes match a naive family and place reference", .tags(.randomized))
    func barometerChangesMatchTheNaivePlaceReference() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let midnight = 1_797_379_200
            let locations: [Coordinate?] = [
                Coordinate(latitude: 39.74, longitude: -104.99),
                Coordinate(latitude: 39.74 + 1.9 / 111.195, longitude: -104.99),
                Coordinate(latitude: 39.74 + 2.3 / 111.195, longitude: -104.99),
                Coordinate(latitude: 39.66, longitude: -105.88),
                nil
            ]
            let weather = (0 ... 26).map { hour in
                PressureHistoryEntry.reading(PressureReading(
                    pressure: Measurement(value: 1_015, unit: .hectopascals),
                    timestamp: Date(timeIntervalSince1970: Double(midnight + hour * 3_600)),
                    source: .weather
                ))
            }
            let readings = (0 ..< generator.integer(in: 0 ... 80)).map { _ in
                let hour = generator.integer(in: 0 ... 26)
                return PressureReading(
                    pressure: Measurement(value: Double(generator.integer(in: 990 ... 1_020)), unit: .hectopascals),
                    timestamp: Date(timeIntervalSince1970: Double(midnight + hour * 3_600 - generator.integer(in: 0 ... 4_000))),
                    source: .barometer,
                    location: locations[generator.integer(in: 0 ... 4)],
                    deviceFamily: generator.bernoulli(0.5) ? .iPhone : .iPad
                )
            }
            func minute(_ reading: PressureReading) -> Int {
                Int((reading.timestamp.timeIntervalSince1970 / 60).rounded(.down))
            }
            func meters(_ first: Coordinate, _ second: Coordinate) -> Double {
                let toRadians = Double.pi / 180
                let halfLatitude = (second.latitude - first.latitude) * toRadians / 2
                let halfLongitude = (second.longitude - first.longitude) * toRadians / 2
                let haversine = sin(halfLatitude) * sin(halfLatitude)
                    + cos(first.latitude * toRadians) * cos(second.latitude * toRadians) * sin(halfLongitude) * sin(halfLongitude)
                return 2 * 6_371_008.8 * asin(haversine.squareRoot())
            }
            let iPhoneMinutes = Set(readings.filter { $0.deviceFamily == .iPhone }.map(minute))
            let kept = readings.filter { $0.deviceFamily == .iPhone || !iPhoneMinutes.contains(minute($0)) }
            func place(of reading: PressureReading) -> Coordinate? {
                if let location = reading.location { return location }
                let fixes = kept.filter { $0.deviceFamily == reading.deviceFamily && $0.location != nil }
                let gaps = fixes.map { abs($0.timestamp.timeIntervalSince(reading.timestamp)) }
                guard let nearest = gaps.min(), nearest <= 3_600 else { return nil }
                return fixes.indices.filter { gaps[$0] == nearest }.min { fixes[$0].timestamp < fixes[$1].timestamp }.flatMap { fixes[$0].location }
            }
            struct Level {
                let value: Double
                let family: DeviceFamily
                let place: Coordinate?
            }
            func level(at hour: Int) -> Level? {
                let time = Double(midnight + hour * 3_600)
                let window = kept.filter { $0.timestamp.timeIntervalSince1970 <= time && time - $0.timestamp.timeIntervalSince1970 <= 300 }
                let family: DeviceFamily = window.contains { $0.deviceFamily == .iPhone } ? .iPhone : .iPad
                let ofFamily = window.filter { $0.deviceFamily == family }
                guard let latest = ofFamily.map(\.timestamp).max() else { return nil }
                let atLatest = ofFamily.filter { $0.timestamp == latest }
                guard let lowest = atLatest.min(by: { $0.pressure.value < $1.pressure.value }) else { return nil }
                return Level(value: lowest.pressure.value, family: family, place: place(of: lowest))
            }
            func change(at hour: Int, since hours: Int) -> Double? {
                guard let now = level(at: hour), let then = level(at: hour - hours), now.family == then.family else { return nil }
                if let first = now.place, let second = then.place, meters(first, second) > 2_000 {
                    return nil
                }
                return now.value - then.value
            }
            let expected = (24 ... 26).map { hour in
                level(at: hour).map { now in
                    TrainingExample.SeriesFeatures(
                        level: now.value,
                        rateOfChange: change(at: hour, since: 1),
                        threeHourChange: change(at: hour, since: 3),
                        sixHourChange: change(at: hour, since: 6),
                        twelveHourChange: change(at: hour, since: 12),
                        twentyFourHourChange: change(at: hour, since: 24)
                    )
                }
            }
            let hours = Date(timeIntervalSince1970: Double(midnight + 24 * 3_600)) ..< Date(timeIntervalSince1970: Double(midnight + 27 * 3_600))
            let entries = weather + generator.shuffled(readings).map(PressureHistoryEntry.reading)

            let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hours)

            #expect(sut.examples.map(\.features.barometer) == expected, "seed \(seed)")
        }
    }
}
