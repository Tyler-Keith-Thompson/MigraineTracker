import BarometerService
import Foundation
import Generators
import MigraineTrackerTestSupport
import PressureHistory
import PropertyBased
import Sampling
import Testing

// The entries every reader of the history starts from, with an iPhone's and an iPad's barometer:
// an iPad reading goes for an iPhone reading of its minute or an iPhone summary of its hour, and an
// iPad summary for any of the iPhone's barometer entries of its hour. 7_200 starts hour 2 since 1970.
@Suite(.timeLimit(.minutes(1)))
struct PressureHistoryEntryDeviceFamilyTests {
    @Test func anIPhoneSummaryDisplacesTheIPadsReadingsAndSummaryOfItsHourAndNoOther() {
        func reading(_ seconds: TimeInterval, _ family: DeviceFamily) -> PressureHistoryEntry {
            .reading(PressureReading(
                pressure: Measurement(value: 100, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: seconds),
                source: .barometer,
                deviceFamily: family
            ))
        }
        func summary(_ start: TimeInterval, _ family: DeviceFamily) -> PressureHistoryEntry {
            .hourly(HourlyPressure(
                start: Date(timeIntervalSince1970: start),
                mean: Measurement(value: 99, unit: .kilopascals),
                minimum: Measurement(value: 99, unit: .kilopascals),
                maximum: Measurement(value: 99, unit: .kilopascals),
                count: 3,
                source: .barometer,
                location: nil,
                deviceFamily: family
            ))
        }
        let iPhoneSummary = summary(7_200, .iPhone)
        let iPadSummary = summary(7_200, .iPad)
        let iPadInHour = reading(7_200 + 1_800, .iPad)
        let iPadNextHour = reading(10_800, .iPad)
        let iPadSummaryNextHour = summary(10_800, .iPad)
        let expected = [iPhoneSummary, iPadNextHour, iPadSummaryNextHour]

        let actual = [iPadSummary, iPhoneSummary, iPadInHour, iPadNextHour, iPadSummaryNextHour].removingSuperseded()

        #expect(actual == expected)
    }

    @Test func anIPhoneReadingDisplacesTheIPadsSummaryOfItsHourButAnIPadReadingDoesNot() {
        let iPhone = PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 100, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 7_260),
            source: .barometer,
            deviceFamily: .iPhone
        ))
        let iPadSummary = PressureHistoryEntry.hourly(HourlyPressure(
            start: Date(timeIntervalSince1970: 7_200),
            mean: Measurement(value: 99, unit: .kilopascals),
            minimum: Measurement(value: 99, unit: .kilopascals),
            maximum: Measurement(value: 99, unit: .kilopascals),
            count: 3,
            source: .barometer,
            location: nil,
            deviceFamily: .iPad
        ))
        let iPad = PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 98, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 7_320),
            source: .barometer,
            deviceFamily: .iPad
        ))
        let expectedWithIPhone = [iPhone, iPad]
        let expectedWithIPad = [iPadSummary, iPad]

        let actualWithIPhone = [iPadSummary, iPhone, iPad].removingSuperseded()
        let actualWithIPad = [iPadSummary, iPad].removingSuperseded()

        #expect(actualWithIPhone == expectedWithIPhone)
        #expect(actualWithIPad == expectedWithIPad)
    }

    // Compaction picks an hour's family from finite figures alone, so an iPhone entry whose
    // pressure isn't finite displaces nothing on read either: not the iPad's summary of its hour,
    // nor the iPad's reading of its minute.
    @Test(arguments: [Double.nan, .infinity, -.infinity])
    func anIPhoneEntryWhosePressureIsNotFiniteDisplacesNothing(kilopascals: Double) {
        let iPhone = PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: kilopascals, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 7_320),
            source: .barometer,
            deviceFamily: .iPhone
        ))
        let iPhoneSummary = PressureHistoryEntry.hourly(HourlyPressure(
            start: Date(timeIntervalSince1970: 7_200),
            mean: Measurement(value: 99, unit: .kilopascals),
            minimum: Measurement(value: kilopascals, unit: .kilopascals),
            maximum: Measurement(value: 99, unit: .kilopascals),
            count: 3,
            source: .barometer,
            location: nil,
            deviceFamily: .iPhone
        ))
        let iPadSummary = PressureHistoryEntry.hourly(HourlyPressure(
            start: Date(timeIntervalSince1970: 7_200),
            mean: Measurement(value: 98, unit: .kilopascals),
            minimum: Measurement(value: 98, unit: .kilopascals),
            maximum: Measurement(value: 98, unit: .kilopascals),
            count: 3,
            source: .barometer,
            location: nil,
            deviceFamily: .iPad
        ))
        let iPad = PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 98, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 7_330),
            source: .barometer,
            deviceFamily: .iPad
        ))
        let expected = [iPadSummary, iPad]

        // The entries that aren't the iPhone's, as one whose pressure is NaN never equals itself.
        let actual = [iPadSummary, iPhone, iPhoneSummary, iPad].removingSuperseded().filter { $0.reading.deviceFamily == .iPad }

        #expect(actual == expected)
    }

    // The weather's readings of an hour are never the barometer's to displace.
    @Test func aWeatherReadingStaysBesideAnIPhoneSummaryOfItsHour() {
        let weather = PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 101.3, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 7_200),
            source: .weather
        ))
        let summary = PressureHistoryEntry.hourly(HourlyPressure(
            start: Date(timeIntervalSince1970: 7_200),
            mean: Measurement(value: 99, unit: .kilopascals),
            minimum: Measurement(value: 99, unit: .kilopascals),
            maximum: Measurement(value: 99, unit: .kilopascals),
            count: 3,
            source: .barometer,
            location: nil
        ))
        let expected = [weather, summary]

        let actual = [weather, summary].removingSuperseded()

        #expect(actual == expected)
    }

    // A naive reference over random barometer readings and summaries of two families across two
    // hours, some of the iPhone's with an infinite pressure: an iPad reading goes when a finite
    // iPhone reading shares its minute or a finite iPhone summary its hour, and an iPad summary when
    // any finite iPhone entry shares its hour; the rest stay in order. (Infinite rather than NaN, as
    // a NaN entry never equals itself.)
    @Test("removingSuperseded leaves out exactly the iPad's entries the iPhone's displace", .tags(.randomized))
    func removingSupersededMatchesTheNaiveFamilyReference() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let count = generator.integer(in: 0 ... 12)
            let entries = (0 ..< count).map { _ in
                let hour = 7_200 + 3_600 * TimeInterval(generator.integer(in: 0 ... 1))
                let family: DeviceFamily = generator.bernoulli(0.5) ? .iPhone : .iPad
                let pressure = generator.bernoulli(0.1) ? Double.infinity : generator.uniform(in: 99 ..< 102)
                guard generator.bernoulli(0.75) else {
                    return PressureHistoryEntry.hourly(HourlyPressure(
                        start: Date(timeIntervalSince1970: hour),
                        mean: Measurement(value: pressure, unit: .kilopascals),
                        minimum: Measurement(value: 99, unit: .kilopascals),
                        maximum: Measurement(value: 102, unit: .kilopascals),
                        count: 3,
                        source: .barometer,
                        location: nil,
                        deviceFamily: family
                    ))
                }
                return PressureHistoryEntry.reading(PressureReading(
                    pressure: Measurement(value: pressure, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: hour + 60 * TimeInterval(generator.integer(in: 0 ... 2))),
                    source: .barometer,
                    deviceFamily: family
                ))
            }
            func minute(_ entry: PressureHistoryEntry) -> Int {
                Int(entry.timestamp.timeIntervalSince1970) / 60
            }
            func hour(_ entry: PressureHistoryEntry) -> Int {
                Int(entry.timestamp.timeIntervalSince1970) / 3_600
            }
            func isSummary(_ entry: PressureHistoryEntry) -> Bool {
                if case .hourly = entry { return true }
                return false
            }
            let iPhone = entries.filter { $0.reading.deviceFamily == .iPhone && $0.reading.pressure.value.isFinite }
            let iPhoneReadingMinutes = Set(iPhone.filter { !isSummary($0) }.map(minute))
            let iPhoneSummaryHours = Set(iPhone.filter(isSummary).map(hour))
            let iPhoneHours = Set(iPhone.map(hour))
            let expected = entries.filter { entry in
                guard entry.reading.deviceFamily == .iPad else { return true }
                if isSummary(entry) { return !iPhoneHours.contains(hour(entry)) }
                return !iPhoneReadingMinutes.contains(minute(entry)) && !iPhoneSummaryHours.contains(hour(entry))
            }

            let actual = entries.removingSuperseded()

            #expect(actual == expected, "seed \(seed)")
        }
    }
}
