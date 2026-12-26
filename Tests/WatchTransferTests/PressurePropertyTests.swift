// Property tests against naive references for what carries pressure between the devices: any batch
// and any report travel unchanged; the watch sends exactly the first reading of each minute, ten to
// a transfer, as a filter and a split of the readings would; whatever batches the iPhone receives,
// in any order with any repeats, the history ends up with each distinct reading once, as a set of
// them would; and a report of any readings is the newest weather reading with the change a direct
// search finds. Each test is self-contained; see the example-based suites beside this one.

import Afluent
import BarometerService
import DependencyInjection
import Foundation
import MigrainePrediction
import Generators
import MigraineTrackerTestSupport
import Mockable
import PressureHistory
import PressureUnits
import PropertyBased
import Sampling
import Testing
import WatchTransfer

@Suite("WatchTransfer: pressure properties", .timeLimit(.minutes(1)))
struct PressurePropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds`
    // for `Gen<UInt64>.always(<seed>)`. Draws are append-only: a new field draws last. Numbers are
    // drawn as any bits that make a finite number half the time, so the extremes travel too.
    @Test("Any batch travels through its user info unchanged", .tags(.randomized))
    func anyBatchTravelsThroughItsUserInfoUnchanged() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            func number() -> Double {
                while true {
                    let value = generator.bernoulli(0.5) ? Double(bitPattern: generator.next()) : generator.uniform(in: -1e10 ..< 1e10)
                    if value.isFinite { return value }
                }
            }
            let readings = (0 ..< generator.integer(in: 0 ... 12)).map { _ in
                PressureReading(
                    pressure: Measurement(value: number(), unit: .kilopascals),
                    timestamp: Date(timeIntervalSinceReferenceDate: number()),
                    source: .barometer
                )
            }
            let expected = PressureReadingBatch(readings: readings)

            let actual = try? PressureReadingBatch(userInfo: expected.userInfo)

            #expect(actual == expected, "seed \(seed)")
            #expect(actual?.readings == readings, "seed \(seed)")
        }
    }

    // Same seeding as above.
    @Test("Any report travels through its context unchanged", .tags(.randomized))
    func anyReportTravelsThroughItsContextUnchanged() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            func number() -> Double {
                while true {
                    let value = generator.bernoulli(0.5) ? Double(bitPattern: generator.next()) : generator.uniform(in: -1e10 ..< 1e10)
                    if value.isFinite { return value }
                }
            }
            let expected = PressureReport(
                pressure: Measurement(value: number(), unit: .hectopascals),
                timestamp: Date(timeIntervalSinceReferenceDate: number()),
                threeHourChange: generator.bernoulli(0.5) ? Measurement(value: number(), unit: .hectopascals) : nil,
                unit: generator.bernoulli(0.5) ? .hectopascals : .inchesOfMercury,
                risk: generator.element(in: [RiskLevel?.none, .low, .moderate, .high]) ?? nil,
                sentAt: generator.bernoulli(0.5) ? Date(timeIntervalSinceReferenceDate: number()) : nil
            )

            let actual = try? PressureReport(applicationContext: expected.applicationContext)

            #expect(actual == expected, "seed \(seed)")
        }
    }

    // Up to 40 readings a few seconds to a few minutes apart, now and then going back, as a clock set
    // back does. The reference keeps a reading whose minute differs from the last one kept, and cuts
    // what it keeps into tens. Same seeding as above.
    @Test("The watch sends the first reading of each minute, ten to a transfer", .tags(.randomized))
    func theWatchSendsTheFirstReadingOfEachMinuteTenToATransfer() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 100, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            var time = Date(timeIntervalSince1970: 1_797_346_800)
            let readings = (0 ..< generator.integer(in: 0 ... 40)).map { _ in
                time = time.addingTimeInterval(generator.bernoulli(0.05) ? -generator.uniform(in: 0 ..< 600) : generator.uniform(in: 0 ..< 150))
                return PressureReading(
                    pressure: Measurement(value: generator.uniform(in: 80 ..< 105), unit: .kilopascals),
                    timestamp: time,
                    source: .barometer
                )
            }
            var lastMinute: Double?
            var kept: [PressureReading] = []
            for reading in readings {
                let minute = (reading.timestamp.timeIntervalSince1970 / 60).rounded(.down)
                if minute != lastMinute {
                    kept.append(reading)
                    lastMinute = minute
                }
            }
            let expected = stride(from: 0, to: kept.count, by: 10).map { start in
                PressureReadingBatch(readings: Array(kept[start ..< min(start + 10, kept.count)]))
            }

            await withTestContainer {
                Container.barometerRecorder.useProduction()
                let (transfers, transfer) = AsyncStream<[String: Data]>.makeStream()
                let session = MockWatchSession()
                given(session).transferUserInfo(.any).willProduce { userInfo in
                    DeferredTask { transfer.yield(userInfo) }.eraseToAnyUnitOfWork()
                }
                Container.watchSession.register { session }
                let (stream, barometer) = AsyncStream<PressureReading>.makeStream()
                for reading in readings {
                    barometer.yield(reading)
                }
                barometer.finish()

                let sut = Container.barometerRecorder()
                await sut.record(stream)
                transfer.finish()
                var actual: [PressureReadingBatch] = []
                for await userInfo in transfers {
                    if let batch = try? PressureReadingBatch(userInfo: userInfo) {
                        actual.append(batch)
                    }
                }

                #expect(actual == expected, "seed \(seed)")
            }
        }
    }

    // A few readings within two hours, sent in up to 8 batches of any of them in any order with
    // repeats, and a phone reading kept before them. Same seeding as above.
    @Test("Any batches keep each distinct reading in the history once", .tags(.randomized))
    func anyBatchesKeepEachDistinctReadingOnce() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 100, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let start = Date(timeIntervalSince1970: 1_797_346_800)
            let pool = (0 ..< generator.integer(in: 1 ... 6)).map { _ in
                PressureReading(
                    pressure: Measurement(value: Double(generator.integer(in: 8_000 ... 8_010)) / 100, unit: .kilopascals),
                    timestamp: start.addingTimeInterval(Double(generator.integer(in: 0 ... 7_200))),
                    source: .barometer
                )
            }
            let batches = (0 ..< generator.integer(in: 0 ... 8)).map { _ in
                (0 ..< generator.integer(in: 0 ... 5)).map { _ in pool[generator.integer(in: 0 ..< pool.count)] }
            }
            let phone = PressureReading(
                pressure: Measurement(value: 79, unit: .kilopascals),
                timestamp: start.addingTimeInterval(3_600),
                source: .barometer
            )
            let expected = Set(batches.flatMap { $0 }).union([phone])

            await withTestContainer {
                Container.pressureReadingReceiver.useProduction()
                Container.pressureHistoryStore.useProduction()
                try? await Container.pressureHistoryStore().append([phone]).execute()

                let sut = Container.pressureReadingReceiver()
                for batch in batches {
                    await sut.receive(PressureReadingBatch(readings: batch))
                }
                let everything = DateInterval(start: .distantPast, end: .distantFuture)
                let actual = (try? await Container.pressureHistoryStore().readings(in: everything).execute()) ?? []

                #expect(Set(actual) == expected, "seed \(seed)")
                #expect(actual.count == expected.count, "seed \(seed)")
            }
        }
    }

    // Up to 30 readings of both sources on a whole-minute grid over a day, some sharing a moment.
    // The reference finds the newest weather moment, its lowest pressure, and the weather reading
    // nearest three hours before it within half an hour (the earlier of two as near, the median of
    // several at one moment). Same seeding as above.
    @Test("A report of any readings is the newest weather reading and its three-hour change", .tags(.randomized))
    func aReportOfAnyReadingsIsTheNewestWeatherReadingAndItsChange() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let start = Date(timeIntervalSince1970: 1_797_346_800)
            let readings = (0 ..< generator.integer(in: 0 ... 30)).map { _ in
                PressureReading(
                    pressure: Measurement(value: Double(generator.integer(in: 9_900 ... 10_300)) / 10, unit: .hectopascals),
                    timestamp: start.addingTimeInterval(Double(generator.integer(in: 0 ... 36)) * 600),
                    source: generator.bernoulli(0.7) ? .weather : .barometer
                )
            }
            let unit: PressureUnit = generator.bernoulli(0.5) ? .hectopascals : .inchesOfMercury
            let weather = readings.filter { $0.source == .weather }
            let expected: PressureReport? = weather.map(\.timestamp).max().map { newest in
                func hectopascals(at moment: Date) -> [Double] {
                    weather.filter { $0.timestamp == moment }.map { $0.pressure.converted(to: .hectopascals).value }
                }
                let atNewest = hectopascals(at: newest)
                func median(_ values: [Double]) -> Double {
                    let sorted = values.sorted()
                    return sorted.count.isMultiple(of: 2) ? (sorted[sorted.count / 2 - 1] + sorted[sorted.count / 2]) / 2 : sorted[sorted.count / 2]
                }
                let target = newest.addingTimeInterval(-3 * 3_600)
                let candidates = Set(weather.map(\.timestamp)).filter { abs($0.timeIntervalSince(target)) <= 1_800 }
                let nearest = candidates.min { (abs($0.timeIntervalSince(target)), $0) < (abs($1.timeIntervalSince(target)), $1) }
                let change = nearest.map { moment in
                    Measurement(
                        value: median(atNewest) - median(hectopascals(at: moment)),
                        unit: UnitPressure.hectopascals
                    )
                }
                return PressureReport(
                    pressure: Measurement(value: atNewest.min() ?? 0, unit: .hectopascals),
                    timestamp: newest,
                    threeHourChange: change,
                    unit: unit
                )
            }

            let actual = PressureReport(readings: readings, unit: unit)

            #expect(actual?.timestamp == expected?.timestamp, "seed \(seed)")
            #expect(actual?.pressure == expected?.pressure, "seed \(seed)")
            #expect(actual?.unit == expected?.unit, "seed \(seed)")
            let actualChange = actual?.threeHourChange?.value
            let expectedChange = expected?.threeHourChange?.value
            #expect((actualChange == nil) == (expectedChange == nil), "seed \(seed)")
            if let actualChange, let expectedChange {
                #expect(abs(actualChange - expectedChange) < 1e-9, "seed \(seed)")
            }
        }
    }
}
