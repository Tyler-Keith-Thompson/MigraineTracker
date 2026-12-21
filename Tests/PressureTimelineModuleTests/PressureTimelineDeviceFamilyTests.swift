import BarometerService
import Foundation
import Generators
import MigraineTrackerTestSupport
import PressureHistory
import PressureUnits
import PropertyBased
import Sampling
import Testing
@testable import PressureTimelineModule

// The barometer's line merges an iPhone's readings with an iPad's, which may be in two places: an
// iPhone at 1013 hPa, an iPad at 1000. A bucket holding both is the iPhone's mean, and the line
// breaks where the family switches, never joining the two. Timestamps count from 2026-12-16 00:00
// UTC, a whole number of days since the reference date the buckets are aligned to.
@Suite
struct PressureTimelineDeviceFamilyTests {
    // Minutes 0 and 1 the iPhone's, 2 and 3 the iPad's, 4 the iPhone's: three segments, each one
    // family's, adjacent but unjoined.
    @Test func theLineBreaksWhereTheDeviceFamilySwitches() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let families: [DeviceFamily] = [.iPhone, .iPhone, .iPad, .iPad, .iPhone]
        let entries = families.enumerated().map { minute, family in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: family == .iPhone ? 1_013 : 1_000, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(minute) * 60),
                source: .barometer,
                deviceFamily: family
            ))
        }
        func point(_ minute: Double, _ hectopascals: Double) -> PressureTimeline.Point {
            PressureTimeline.Point(time: midnight.addingTimeInterval(minute * 60), pressure: Measurement(value: hectopascals, unit: .hectopascals))
        }
        let expected = [
            PressureTimeline.Segment(points: [point(0, 1_013), point(1, 1_013)], deviceFamily: .iPhone),
            PressureTimeline.Segment(points: [point(2, 1_000), point(3, 1_000)], deviceFamily: .iPad),
            PressureTimeline.Segment(points: [point(4, 1_013)], deviceFamily: .iPhone)
        ]

        let sut = PressureTimeline(entries: entries, source: .barometer, unit: .hectopascals)

        #expect(sut.segments == expected)
    }

    // A week of minutes, alternating, is drawn in half-hour buckets (336, within 500): every bucket
    // holds both, so every point is the iPhone's 1013, in one segment.
    @Test func aBucketHoldingBothFamiliesIsTheIPhonesMean() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = (0 ..< 7 * 24 * 60).map { minute in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: minute.isMultiple(of: 2) ? 1_013 : 1_000, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(minute) * 60),
                source: .barometer,
                deviceFamily: minute.isMultiple(of: 2) ? .iPhone : .iPad
            ))
        }
        let expectedPressures = [Double](repeating: 1_013, count: 336)
        let expectedFamilies: [DeviceFamily?] = [.iPhone]

        let sut = PressureTimeline(entries: entries, source: .barometer, unit: .hectopascals)

        #expect(sut.bucketWidth == 1_800)
        #expect(sut.segments.flatMap(\.points).map(\.pressure.value) == expectedPressures)
        #expect(sut.segments.map(\.deviceFamily) == expectedFamilies)
    }

    // An hour summed up keeps its family: the iPad's summary of 00:00 and the iPhone's of 01:00 are
    // two segments.
    @Test func summariesOfTwoFamiliesAreTwoSegments() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [DeviceFamily.iPad, .iPhone].enumerated().map { hour, family in
            PressureHistoryEntry.hourly(HourlyPressure(
                start: midnight.addingTimeInterval(Double(hour) * 3_600),
                mean: Measurement(value: family == .iPhone ? 1_013 : 1_000, unit: .hectopascals),
                minimum: Measurement(value: 999, unit: .hectopascals),
                maximum: Measurement(value: 1_014, unit: .hectopascals),
                count: 60,
                source: .barometer,
                location: nil,
                deviceFamily: family
            ))
        }
        let expectedFamilies: [DeviceFamily?] = [.iPad, .iPhone]

        let sut = PressureTimeline(entries: entries, source: .barometer, unit: .hectopascals)

        #expect(sut.segments.map(\.deviceFamily) == expectedFamilies)
        #expect(sut.segments.map(\.points.count) == [1, 1])
    }

    @Test func theWeathersLineHasNoFamily() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_013, unit: .hectopascals),
            timestamp: midnight,
            source: .weather
        ))]
        let expected: [DeviceFamily?] = [nil]

        let sut = PressureTimeline(entries: entries, source: .weather, unit: .hectopascals)

        #expect(sut.segments.map(\.deviceFamily) == expected)
    }

    // A moment holds an iPhone's point at 1013 and an iPad's at 1000 three hours after one of each
    // family three hours before: the moment is the iPhone's, its change from the iPhone's alone.
    // The iPhone's 1010 then makes 3 hPa; an iPad's alone three hours before makes none.
    @Test(arguments: [(earlierIPhone: true, expected: Optional(3.0)), (earlierIPhone: false, expected: nil)])
    func aMomentsBarometerChangeIsMeasuredFromTheSameFamilyAlone(earlierIPhone: Bool, expected: Double?) throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        func reading(_ minute: Double, _ hectopascals: Double, _ family: DeviceFamily) -> PressureHistoryEntry {
            .reading(PressureReading(
                pressure: Measurement(value: hectopascals, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(minute * 60),
                source: .barometer,
                deviceFamily: family
            ))
        }
        let earlier = earlierIPhone ? [reading(0, 1_010, .iPhone), reading(1, 990, .iPad)] : [reading(1, 990, .iPad)]
        let entries = earlier + [reading(180, 1_013, .iPhone), reading(181, 1_000, .iPad)]
        let weather = (0 ... 3).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_015, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather
            ))
        }
        let timelines = [
            PressureTimeline(entries: weather, source: .weather, unit: .hectopascals),
            PressureTimeline(entries: entries, source: .barometer, unit: .hectopascals)
        ]
        let expectedPressure = 1_013.0

        let sut = PressureMoments(timelines: timelines, migraines: [])
        let moment = try #require(sut.moment(at: midnight.addingTimeInterval(3 * 3_600)))
        let barometer = try #require(moment.readings.first { $0.source == .barometer })

        #expect(barometer.pressure?.value == expectedPressure)
        #expect(barometer.threeHourChange?.converted(to: .hectopascals).value == expected)
    }

    // A naive reference over random barometer readings of both families: each bucket is the mean of
    // its iPhone readings when it holds any, else of its iPad's, and consecutive buckets join only
    // when adjacent and of one family.
    @Test("The barometer's segments match a naive family reference", .tags(.randomized))
    func segmentsMatchTheNaiveFamilyReference() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let midnight = 1_797_379_200
            let readings = (0 ..< generator.integer(in: 0 ... 40)).map { index in
                PressureReading(
                    pressure: Measurement(value: Double(generator.integer(in: 990 ... 1_020)), unit: .hectopascals),
                    timestamp: Date(timeIntervalSince1970: Double(midnight + generator.integer(in: 0 ... 29) * 60 + index % 60)),
                    source: .barometer,
                    deviceFamily: generator.bernoulli(0.5) ? .iPhone : .iPad
                )
            }
            func minute(_ reading: PressureReading) -> Int {
                Int(reading.timestamp.timeIntervalSince1970) / 60
            }
            let iPhoneMinutes = Set(readings.filter { $0.deviceFamily == .iPhone }.map(minute))
            let kept = readings.filter { $0.deviceFamily == .iPhone || !iPhoneMinutes.contains(minute($0)) }
            var expected: [PressureTimeline.Segment] = []
            var run: [PressureTimeline.Point] = []
            var runFamily: DeviceFamily?
            var previousMinute: Int?
            for bucket in Set(kept.map(minute)).sorted() {
                let inBucket = kept.filter { minute($0) == bucket }
                let family: DeviceFamily = inBucket.contains { $0.deviceFamily == .iPhone } ? .iPhone : .iPad
                let values = inBucket.filter { $0.deviceFamily == family }.map(\.pressure.value)
                let point = PressureTimeline.Point(
                    time: Date(timeIntervalSince1970: Double(bucket * 60)),
                    pressure: Measurement(value: values.reduce(0, +) / Double(values.count), unit: .hectopascals)
                )
                if previousMinute != bucket - 1 || runFamily != family, !run.isEmpty {
                    expected.append(PressureTimeline.Segment(points: run, deviceFamily: runFamily))
                    run = []
                }
                run.append(point)
                runFamily = family
                previousMinute = bucket
            }
            if !run.isEmpty {
                expected.append(PressureTimeline.Segment(points: run, deviceFamily: runFamily))
            }

            let sut = PressureTimeline(
                entries: generator.shuffled(readings).map(PressureHistoryEntry.reading),
                source: .barometer,
                unit: .hectopascals
            )

            #expect(sut.segments.count == expected.count, "seed \(seed)")
            for (actual, reference) in zip(sut.segments, expected) {
                #expect(actual.deviceFamily == reference.deviceFamily, "seed \(seed)")
                #expect(actual.points.map(\.time) == reference.points.map(\.time), "seed \(seed)")
                for (actualPoint, referencePoint) in zip(actual.points, reference.points) {
                    #expect(abs(actualPoint.pressure.value - referencePoint.pressure.value) < 1e-9, "seed \(seed)")
                }
            }
        }
    }
}
