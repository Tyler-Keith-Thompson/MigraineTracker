// Property tests against a naive reference: whatever readings are appended, in however many
// batches, a range gives back exactly the reference's filter of them by `DateInterval.contains`,
// oldest first. Each test is self-contained; see PressureHistoryStoreTests.swift.

import Afluent
import BarometerService
import DependencyInjection
import Foundation
import Generators
import MigraineTrackerTestSupport
import PressureHistory
import PropertyBased
import Sampling
import Testing

@Suite("PressureHistory: properties", .timeLimit(.minutes(1)))
struct PressureHistoryPropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds`
    // for `Gen<UInt64>.always(<seed>)` (not `.fixedSeed`, which replays swift-property-based's own
    // generator and changes between its releases). Draws are append-only: a new field draws last.
    // Timestamps are whole seconds in a small span, so readings share moments and land on the
    // range's ends.
    @Test("A range gives back the readings inside it, oldest first", .tags(.randomized))
    func aRangeGivesBackTheReadingsInsideIt() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 100, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let batchCount = generator.integer(in: 0 ... 4)
            let batches = (0 ..< batchCount).map { _ in
                (0 ..< generator.integer(in: 0 ... 10)).map { _ in
                    PressureReading(
                        pressure: Measurement(value: generator.uniform(in: 80 ..< 110), unit: .kilopascals),
                        timestamp: Date(timeIntervalSince1970: Double(generator.integer(in: 0 ... 60))),
                        source: .barometer
                    )
                }
            }
            let interval = DateInterval(
                start: Date(timeIntervalSince1970: Double(generator.integer(in: 0 ... 60))),
                duration: Double(generator.integer(in: 0 ... 30))
            )
            let expected = batches.joined().filter { interval.contains($0.timestamp) }.sorted { $0.timestamp < $1.timestamp }

            await withTestContainer {
                Container.pressureHistoryStore.useProduction()

                let sut = Container.pressureHistoryStore()
                var actual: [PressureReading] = []
                do {
                    for batch in batches {
                        try await sut.append(batch).execute()
                    }
                    actual = try await sut.readings(in: interval).execute()
                } catch {
                    Issue.record(error, "seed \(seed)")
                }

                // Readings taken at the same moment come back in no set order, so the order is
                // pinned through the timestamps and the readings as a multiset.
                let byMomentThenPressure: (PressureReading, PressureReading) -> Bool = {
                    ($0.timestamp, $0.pressure.value) < ($1.timestamp, $1.pressure.value)
                }
                #expect(actual.map(\.timestamp) == expected.map(\.timestamp), "seed \(seed)")
                #expect(actual.sorted(by: byMomentThenPressure) == expected.sorted(by: byMomentThenPressure), "seed \(seed)")
            }
        }
    }

    // Readings spread over a few hours, at fractional seconds, so ranges start and end inside
    // hours, on their edges and across several: the store files readings by hour and checks each
    // against the range's exact ends. Same seeding as above.
    @Test("A range across hours gives back the readings inside it, oldest first", .tags(.randomized))
    func aRangeAcrossHoursGivesBackTheReadingsInsideIt() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 100, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let hour = 3_600.0
            let readings = (0 ..< generator.integer(in: 0 ... 20)).map { _ in
                PressureReading(
                    pressure: Measurement(value: generator.uniform(in: 80 ..< 110), unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: generator.bernoulli(0.25)
                        ? Double(generator.integer(in: -2 ... 4)) * hour
                        : generator.uniform(in: -2 * hour ..< 4 * hour)),
                    source: .barometer
                )
            }
            let start = generator.bernoulli(0.25)
                ? Double(generator.integer(in: -2 ... 4)) * hour
                : generator.uniform(in: -2 * hour ..< 4 * hour)
            let interval = DateInterval(
                start: Date(timeIntervalSince1970: start),
                duration: generator.uniform(in: 0 ..< 3 * hour)
            )
            let expected = readings.filter { interval.contains($0.timestamp) }.sorted { $0.timestamp < $1.timestamp }

            await withTestContainer {
                Container.pressureHistoryStore.useProduction()

                let sut = Container.pressureHistoryStore()
                var actual: [PressureReading] = []
                do {
                    try await sut.append(readings).execute()
                    actual = try await sut.readings(in: interval).execute()
                } catch {
                    Issue.record(error, "seed \(seed)")
                }

                // Timestamps drawn from a continuous range almost never repeat; where whole hours
                // do, the order of equal moments is pinned through the multiset.
                let byMomentThenPressure: (PressureReading, PressureReading) -> Bool = {
                    ($0.timestamp, $0.pressure.value) < ($1.timestamp, $1.pressure.value)
                }
                #expect(actual.map(\.timestamp) == expected.map(\.timestamp), "seed \(seed)")
                #expect(actual.sorted(by: byMomentThenPressure) == expected.sorted(by: byMomentThenPressure), "seed \(seed)")
            }
        }
    }

    // Readings within three hours either side of the hour the 90 days end in, at fractional
    // seconds, often several in one minute and from both sources, compacted at a `now` 90 days on.
    // The reference works the result out the plain way: the earliest (then lowest) reading of each
    // source's minute, then the barometer's in hours before the boundary hour as one summary each.
    // A second run must change nothing. Same seeding as above.
    @Test("Compaction keeps what a naive reference keeps, and a second run changes nothing", .tags(.randomized))
    func compactionMatchesANaiveReference() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 100, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let now = Date(timeIntervalSince1970: 1_797_349_920)
            let boundaryHourStart = 1_789_570_800.0
            var readings: [PressureReading] = []
            for _ in 0 ..< generator.integer(in: 0 ... 30) {
                let timestamp = generator.bernoulli(0.3) && !readings.isEmpty
                    ? readings[generator.integer(in: 0 ..< readings.count)].timestamp.addingTimeInterval(generator.uniform(in: 0 ..< 20))
                    : Date(timeIntervalSince1970: boundaryHourStart + generator.uniform(in: -3 * 3_600 ..< 3 * 3_600))
                readings.append(PressureReading(
                    pressure: Measurement(value: generator.uniform(in: 95 ..< 105), unit: .kilopascals),
                    timestamp: timestamp,
                    source: generator.bernoulli(0.7) ? .barometer : .weather
                ))
            }
            let interval = DateInterval(start: .distantPast, end: .distantFuture)

            var earliest: [String: PressureReading] = [:]
            for reading in readings {
                let key = "\(reading.source) \((reading.timestamp.timeIntervalSince1970 / 60).rounded(.down))"
                if let kept = earliest[key],
                   (kept.timestamp, kept.pressure.value) <= (reading.timestamp, reading.pressure.value) {
                    continue
                }
                earliest[key] = reading
            }
            let kept = earliest.values.sorted { ($0.timestamp, $0.pressure.value) < ($1.timestamp, $1.pressure.value) }
            let summedUp = kept.filter { $0.source == .barometer && $0.timestamp.timeIntervalSince1970 < boundaryHourStart }
            let byHour = Dictionary(grouping: summedUp) { ($0.timestamp.timeIntervalSince1970 / 3_600).rounded(.down) }
            let expectedSummaries = byHour.keys.sorted().map { hour in
                let pressures = byHour[hour, default: []].map(\.pressure.value)
                return HourlyPressure(
                    start: Date(timeIntervalSince1970: hour * 3_600),
                    mean: Measurement(value: pressures.reduce(0, +) / Double(pressures.count), unit: .kilopascals),
                    minimum: Measurement(value: pressures.min() ?? 0, unit: .kilopascals),
                    maximum: Measurement(value: pressures.max() ?? 0, unit: .kilopascals),
                    count: pressures.count,
                    source: .barometer,
                    location: nil
                )
            }
            let expectedReadings = kept.filter { !($0.source == .barometer && $0.timestamp.timeIntervalSince1970 < boundaryHourStart) }

            await withTestContainer {
                Container.pressureHistoryStore.useProduction()

                let sut = Container.pressureHistoryStore()
                var actual: [PressureHistoryEntry] = []
                var second: PressureHistoryCompaction?
                var afterSecond: [PressureHistoryEntry] = []
                do {
                    try await sut.append(readings).execute()
                    _ = try await sut.compact(now: now).execute()
                    actual = try await sut.entries(in: interval).execute()
                    second = try await sut.compact(now: now).execute()
                    afterSecond = try await sut.entries(in: interval).execute()
                } catch {
                    Issue.record(error, "seed \(seed)")
                }

                let actualReadings = actual.compactMap { entry -> PressureReading? in
                    if case .reading(let reading) = entry { reading } else { nil }
                }
                let actualSummaries = actual.compactMap { entry -> HourlyPressure? in
                    if case .hourly(let hourly) = entry { hourly } else { nil }
                }
                #expect(actual.map(\.timestamp) == actual.map(\.timestamp).sorted(), "seed \(seed)")
                #expect(Set(actualReadings) == Set(expectedReadings), "seed \(seed)")
                #expect(actualReadings.count == expectedReadings.count, "seed \(seed)")
                #expect(actualSummaries.map(\.start) == expectedSummaries.map(\.start), "seed \(seed)")
                for (actualSummary, expectedSummary) in zip(actualSummaries, expectedSummaries) {
                    #expect(actualSummary.count == expectedSummary.count, "seed \(seed)")
                    #expect(actualSummary.minimum == expectedSummary.minimum, "seed \(seed)")
                    #expect(actualSummary.maximum == expectedSummary.maximum, "seed \(seed)")
                    #expect(abs(actualSummary.mean.value - expectedSummary.mean.value) < 1e-9, "seed \(seed)")
                }
                #expect(second == .unchanged, "seed \(seed)")
                #expect(afterSecond == actual, "seed \(seed)")
            }
        }
    }

    // Rounds of readings around the boundary hour, each round appended and then compacted at a
    // `now` later than the last, so later rounds sum up more hours and their late readings merge
    // into the summaries earlier rounds wrote. Readings share minutes, moments and pressures, some
    // with a location, the weather's sometimes with conditions and sometimes with air quality, some
    // shared, so thinning's every tie-break is reached. The reference runs the rules round by round
    // the plain way: the readings still kept as taken are thinned to the first of each source's
    // minute (earliest, then with conditions, then with air quality, then lowest, then located, then
    // lowest latitude and longitude, then each condition, then each air quality value),
    // then the barometer's in hours ended 90 days before that round's `now` are folded into the
    // hour's summary, weighted by count, keeping the summary's location or else the earliest
    // reading's. A last run at the last `now` must change nothing. Same seeding as above.
    @Test("Compaction run after run keeps what a naive reference keeps, merging into earlier summaries", .tags(.randomized))
    func repeatedCompactionMatchesANaiveReference() async {
        // A reading of `appended`, or none when there are none, drawn with one integer draw.
        func anyOf(_ appended: [PressureReading], using generator: inout Xoshiro256StarStar) -> PressureReading? {
            appended.isEmpty ? nil : appended[generator.integer(in: 0 ..< appended.count)]
        }
        // One reading: often at the moment of, or seconds after, one already drawn, sometimes at
        // its pressure, sometimes with a location.
        func reading(after appended: [PressureReading], boundaryHourStart: Double, using generator: inout Xoshiro256StarStar) -> PressureReading {
            let timestamp: Date
            if generator.bernoulli(0.4), let other = anyOf(appended, using: &generator) {
                timestamp = generator.bernoulli(0.5) ? other.timestamp : other.timestamp.addingTimeInterval(generator.uniform(in: 0 ..< 20))
            } else {
                timestamp = Date(timeIntervalSince1970: boundaryHourStart + generator.uniform(in: -4 * 3_600 ..< 4 * 3_600))
            }
            let shared = generator.bernoulli(0.3) ? anyOf(appended, using: &generator) : nil
            let pressure = shared?.pressure.value ?? generator.uniform(in: 95 ..< 105)
            let location = generator.bernoulli(0.4)
                ? Coordinate(latitude: Double(generator.integer(in: -2 ... 2)), longitude: Double(generator.integer(in: -2 ... 2)))
                : nil
            let source: PressureSource = generator.bernoulli(0.8) ? .barometer : .weather
            return PressureReading(
                pressure: Measurement(value: pressure, unit: .kilopascals),
                timestamp: timestamp,
                source: source,
                location: location,
                conditions: source == .weather && generator.bernoulli(0.6) ? conditions(using: &generator) : nil,
                airQuality: source == .weather && generator.bernoulli(0.6) ? airQuality(using: &generator) : nil
            )
        }
        // Air quality of a few small values, each there or not, so readings share them often.
        func airQuality(using generator: inout Xoshiro256StarStar) -> AirQuality {
            func value() -> Double? {
                generator.bernoulli(0.5) ? Double(generator.integer(in: 0 ... 2)) : nil
            }
            return AirQuality(
                pm25: value(), pm10: value(), ozone: value(), nitrogenDioxide: value(), usAirQualityIndex: value(), alderPollen: value(),
                birchPollen: value(), grassPollen: value(), mugwortPollen: value(), olivePollen: value(), ragweedPollen: value()
            )
        }
        // Weather conditions of a few small values, each there or not, so readings share them often.
        func conditions(using generator: inout Xoshiro256StarStar) -> WeatherConditions {
            func value() -> Double? {
                generator.bernoulli(0.5) ? Double(generator.integer(in: -1 ... 1)) : nil
            }
            return WeatherConditions(
                temperature: value().map { Measurement(value: $0, unit: .celsius) },
                relativeHumidity: value(),
                dewPoint: value().map { Measurement(value: $0, unit: .celsius) },
                apparentTemperature: value().map { Measurement(value: $0, unit: .celsius) },
                windSpeed: value().map { Measurement(value: $0, unit: .kilometersPerHour) },
                windGusts: value().map { Measurement(value: $0, unit: .kilometersPerHour) },
                precipitation: value().map { Measurement(value: $0, unit: .millimeters) },
                cloudCover: value()
            )
        }
        // What thinning compares after the time, in order: conditions over none, air quality over
        // none, the pressure, a location over none and where, then each condition, then each air
        // quality value, one that is there first, then the lower.
        func thinningKeys(_ reading: PressureReading) -> [Double] {
            let conditions = reading.conditions.map { conditions in
                [
                    conditions.temperature?.value, conditions.relativeHumidity, conditions.dewPoint?.value,
                    conditions.apparentTemperature?.value, conditions.windSpeed?.value, conditions.windGusts?.value,
                    conditions.precipitation?.value, conditions.cloudCover
                ]
            }
            let air = reading.airQuality.map { air in
                [
                    air.pm25, air.pm10, air.ozone, air.nitrogenDioxide, air.usAirQualityIndex, air.alderPollen, air.birchPollen,
                    air.grassPollen, air.mugwortPollen, air.olivePollen, air.ragweedPollen
                ]
            }
            return [
                conditions == nil ? 1 : 0,
                air == nil ? 1 : 0,
                reading.pressure.value,
                reading.location == nil ? 1 : 0,
                reading.location?.latitude ?? 0,
                reading.location?.longitude ?? 0
            ] + (conditions ?? []).flatMap { [$0 == nil ? 1 : 0, $0 ?? 0] } + (air ?? []).flatMap { [$0 == nil ? 1 : 0, $0 ?? 0] }
        }
        // Whether `lhs` is the reading thinning keeps over `rhs` in their source's minute.
        func precedes(_ lhs: PressureReading, _ rhs: PressureReading) -> Bool {
            lhs.timestamp == rhs.timestamp ? thinningKeys(lhs).lexicographicallyPrecedes(thinningKeys(rhs)) : lhs.timestamp < rhs.timestamp
        }
        // `readings` thinned to the first of each source's minute.
        func thinned(_ readings: [PressureReading]) -> [PressureReading] {
            var first: [String: PressureReading] = [:]
            for reading in readings {
                let key = "\(reading.source) \((reading.timestamp.timeIntervalSince1970 / 60).rounded(.down))"
                if let kept = first[key], !precedes(reading, kept) { continue }
                first[key] = reading
            }
            return Array(first.values)
        }
        // `earlier`, the hour's summary so far, with `folded` summed into it.
        func summary(of folded: [PressureReading], hour: Double, mergedWith earlier: HourlyPressure?) -> HourlyPressure {
            let pressures = folded.map(\.pressure.value)
            let count = pressures.count + (earlier?.count ?? 0)
            let total = pressures.reduce(0, +) + (earlier.map { $0.mean.value * Double($0.count) } ?? 0)
            return HourlyPressure(
                start: Date(timeIntervalSince1970: hour * 3_600),
                mean: Measurement(value: total / Double(count), unit: .kilopascals),
                minimum: Measurement(value: (pressures + (earlier.map { [$0.minimum.value] } ?? [])).min() ?? 0, unit: .kilopascals),
                maximum: Measurement(value: (pressures + (earlier.map { [$0.maximum.value] } ?? [])).max() ?? 0, unit: .kilopascals),
                count: count,
                source: .barometer,
                location: earlier?.location ?? folded.sorted { $0.timestamp < $1.timestamp }.lazy.compactMap(\.location).first
            )
        }

        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 100, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let firstNow = 1_797_349_920.0
            let boundaryHourStart = 1_789_570_800.0
            var appended: [PressureReading] = []
            var batches: [[PressureReading]] = []
            var nows: [Date] = []
            var now = firstNow
            for _ in 0 ..< generator.integer(in: 1 ... 4) {
                let batch = (0 ..< generator.integer(in: 0 ... 12)).reduce(into: [PressureReading]()) { batch, _ in
                    batch.append(reading(after: appended + batch, boundaryHourStart: boundaryHourStart, using: &generator))
                }
                appended += batch
                batches.append(batch)
                nows.append(Date(timeIntervalSince1970: now))
                now += Double(generator.integer(in: 0 ... 3)) * 3_600 + generator.uniform(in: 0 ..< 3_600)
            }
            let interval = DateInterval(start: .distantPast, end: .distantFuture)

            var expectedReadings: [PressureReading] = []
            var expectedSummaries: [Double: HourlyPressure] = [:]
            for (batch, roundNow) in zip(batches, nows) {
                let kept = thinned(expectedReadings + batch)
                let boundary = ((roundNow.timeIntervalSince1970 - 90 * 86_400) / 3_600).rounded(.down)
                let isSummedUp = { (reading: PressureReading) in
                    reading.source == .barometer && (reading.timestamp.timeIntervalSince1970 / 3_600).rounded(.down) < boundary
                }
                let byHour = Dictionary(grouping: kept.filter(isSummedUp)) { ($0.timestamp.timeIntervalSince1970 / 3_600).rounded(.down) }
                for (hour, folded) in byHour {
                    expectedSummaries[hour] = summary(of: folded, hour: hour, mergedWith: expectedSummaries[hour])
                }
                expectedReadings = kept.filter { !isSummedUp($0) }
            }
            let expectedSummaryList = expectedSummaries.keys.sorted().compactMap { expectedSummaries[$0] }

            await withTestContainer {
                Container.pressureHistoryStore.useProduction()

                let sut = Container.pressureHistoryStore()
                var actual: [PressureHistoryEntry] = []
                var last: PressureHistoryCompaction?
                do {
                    for (batch, roundNow) in zip(batches, nows) {
                        try await sut.append(batch).execute()
                        _ = try await sut.compact(now: roundNow).execute()
                    }
                    actual = try await sut.entries(in: interval).execute()
                    last = try await sut.compact(now: nows.last ?? Date(timeIntervalSince1970: firstNow)).execute()
                } catch {
                    Issue.record(error, "seed \(seed)")
                }

                let actualReadings = actual.compactMap { entry -> PressureReading? in
                    if case .reading(let reading) = entry { reading } else { nil }
                }
                let actualSummaries = actual.compactMap { entry -> HourlyPressure? in
                    if case .hourly(let hourly) = entry { hourly } else { nil }
                }
                .sorted { $0.start < $1.start }
                #expect(Set(actualReadings) == Set(expectedReadings), "seed \(seed)")
                #expect(actualReadings.count == expectedReadings.count, "seed \(seed)")
                #expect(actualSummaries.map(\.start) == expectedSummaryList.map(\.start), "seed \(seed)")
                for (actualSummary, expectedSummary) in zip(actualSummaries, expectedSummaryList) {
                    #expect(actualSummary.count == expectedSummary.count, "seed \(seed)")
                    #expect(actualSummary.minimum == expectedSummary.minimum, "seed \(seed)")
                    #expect(actualSummary.maximum == expectedSummary.maximum, "seed \(seed)")
                    #expect(actualSummary.location == expectedSummary.location, "seed \(seed)")
                    #expect(abs(actualSummary.mean.value - expectedSummary.mean.value) < 1e-9, "seed \(seed)")
                }
                #expect(last == .unchanged, "seed \(seed)")
            }
        }
    }
}
