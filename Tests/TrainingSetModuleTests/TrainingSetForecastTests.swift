import BarometerService
import Foundation
import Generators
import MigraineTrackerTestSupport
import PressureHistory
import PropertyBased
import Sampling
import Testing
@testable import TrainingSetModule

// Timestamps count from 2026-12-16 00:00 UTC, a whole hour since 1970. Values are written in
// quarters, so every change between them is exact in a double.
@Suite
struct TrainingSetForecastTests {
    // The history holds every hour from 0 to 30, the pressure falling a quarter an hour to hour 20
    // and rising after, the temperature half the hour and the humidity the hour. Hour 0's day after
    // is all in the history; hour 10's 24-hour changes need hour 34, which it doesn't hold, and so
    // does its low.
    @Test func whatFollowsAPastHourComesFromTheHistory() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        func pressure(_ hour: Int) -> Double {
            hour <= 20 ? 1_013 - Double(hour) * 0.25 : 1_008 + Double(hour - 20) * 0.25
        }
        let entries = (0 ... 30).map { (hour: Int) -> PressureHistoryEntry in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: pressure(hour), unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather,
                conditions: WeatherConditions(temperature: Measurement(value: Double(hour) * 0.5, unit: .celsius), relativeHumidity: Double(hour))
            ))
        }
        let hours = midnight ..< midnight.addingTimeInterval(11 * 3_600)
        let expectedFirst = TrainingExample.ForecastFeatures(
            pressure: .init(sixHourChange: -1.5, twelveHourChange: -3, twentyFourHourChange: -4),
            pressureLow: .init(change: -5, hoursToLow: 20),
            temperature: .init(sixHourChange: 3, twelveHourChange: 6, twentyFourHourChange: 12),
            relativeHumidity: .init(sixHourChange: 6, twelveHourChange: 12, twentyFourHourChange: 24)
        )
        let expectedTenth = TrainingExample.ForecastFeatures(
            pressure: .init(sixHourChange: -1.5, twelveHourChange: -2, twentyFourHourChange: nil),
            pressureLow: nil,
            temperature: .init(sixHourChange: 3, twelveHourChange: 6, twentyFourHourChange: nil),
            relativeHumidity: .init(sixHourChange: 6, twelveHourChange: 12, twentyFourHourChange: nil)
        )

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hours)

        #expect(sut.examples.first?.features.forecast == expectedFirst)
        #expect(sut.examples.last?.features.forecast == expectedTenth)
        #expect(sut.examples.count == 11)
    }

    // The history ends at hour 0, now; the forecast gives hours 0 to 30, its pressure falling a
    // quarter an hour. The forecast's own hour 0 says 1,020 hPa, which the history's reading of it
    // outranks, and the forecast's readings make no example of their own.
    @Test func whatFollowsTheHourOfNowComesFromTheForecastWhereTheHistoryEnds() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let history = [PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_013, unit: .hectopascals),
            timestamp: midnight,
            source: .weather,
            conditions: WeatherConditions(temperature: Measurement(value: 10, unit: .celsius), relativeHumidity: 50)
        ))]
        let forecast = (0 ... 30).map { (hour: Int) -> PressureReading in
            let hectopascals: Double = hour == 0 ? 1_020 : 1_013 - Double(hour) * 0.25
            return PressureReading(
                pressure: Measurement(value: hectopascals, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .forecast,
                conditions: WeatherConditions(
                    temperature: Measurement(value: 10 - Double(hour) * 0.25, unit: .celsius),
                    relativeHumidity: 50 + Double(hour)
                )
            )
        }
        let hours = midnight ..< midnight.addingTimeInterval(31 * 3_600)
        let expected = TrainingExample.ForecastFeatures(
            pressure: .init(sixHourChange: -1.5, twelveHourChange: -3, twentyFourHourChange: -6),
            pressureLow: .init(change: -6, hoursToLow: 24),
            temperature: .init(sixHourChange: -1.5, twelveHourChange: -3, twentyFourHourChange: -6),
            relativeHumidity: .init(sixHourChange: 6, twelveHourChange: 12, twentyFourHourChange: 24)
        )

        let sut = try TrainingSet(entries: history, migraineStarts: [], hours: hours, forecast: forecast)

        #expect(sut.examples.count == 1)
        #expect(sut.examples.first?.features.forecast == expected)
        #expect(sut.examples.first?.features.weather.level == 1_013)
    }

    // A reading in the forecast that isn't the forecast's (the weather's, or the barometer's) is
    // passed over: with nothing else after the hour, nothing follows it.
    @Test func aForecastReadingOfAnotherSourceIsPassedOver() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let history = [PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_013, unit: .hectopascals),
            timestamp: midnight,
            source: .weather
        ))]
        let forecast = (1 ... 24).map { (hour: Int) -> PressureReading in
            PressureReading(
                pressure: Measurement(value: 1_000, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: hour.isMultiple(of: 2) ? .weather : .barometer,
                conditions: WeatherConditions(temperature: Measurement(value: 0, unit: .celsius))
            )
        }
        let expected = TrainingExample.ForecastFeatures(pressure: .init(sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil))

        let sut = try TrainingSet(entries: history, migraineStarts: [], hours: midnight ..< midnight.addingTimeInterval(3_600), forecast: forecast)

        #expect(sut.examples.first?.features.forecast == expected)
    }

    // A pressure that only rises has a low above the hour's, the first hour after; a gap in the day
    // after leaves no low, though the changes it doesn't need are there. Two hours tied for the
    // lowest give the first.
    @Test func theLowIsTheFirstLowestOfEveryHourOfTheDayAfter() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        func entries(_ pressure: (Int) -> Double?) -> [PressureHistoryEntry] {
            (0 ... 24).compactMap { hour in
                pressure(hour).map {
                    PressureHistoryEntry.reading(PressureReading(
                        pressure: Measurement(value: $0, unit: .hectopascals),
                        timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                        source: .weather
                    ))
                }
            }
        }
        let hour = midnight ..< midnight.addingTimeInterval(3_600)
        let expectedRising = TrainingExample.LowAhead(change: 0.25, hoursToLow: 1)
        let expectedTied = TrainingExample.LowAhead(change: -2, hoursToLow: 5)

        let rising = try TrainingSet(entries: entries { 1_000 + Double($0) * 0.25 }, migraineStarts: [], hours: hour)
        let gap = try TrainingSet(entries: entries { $0 == 17 ? nil : 1_000 }, migraineStarts: [], hours: hour)
        let tied = try TrainingSet(entries: entries { [5, 9].contains($0) ? 998 : 1_000 }, migraineStarts: [], hours: hour)

        #expect(rising.examples.first?.features.forecast.pressureLow == expectedRising)
        #expect(gap.examples.first?.features.forecast.pressureLow == nil)
        #expect(gap.examples.first?.features.forecast.pressure?.twentyFourHourChange == 0)
        #expect(tied.examples.first?.features.forecast.pressureLow == expectedTied)
    }

    // The newest weather reading is at hour 0 and now is 2 hours and 10 minutes or 3 hours later, so
    // the newest hour of the three before now with a reading is 0. The forecast read from that
    // reading's hour gives every hour after it, those behind now too, its pressure falling a quarter
    // an hour: the low and every change ahead are known.
    @Test(arguments: [130, 180])
    func aForecastFromTheNewestReadingsHourGivesTheLowAndEveryChangeAheadOfAnOlderReading(minutesOld: Int) throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let now = midnight.addingTimeInterval(Double(minutesOld) * 60)
        let history = [PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_013, unit: .hectopascals),
            timestamp: midnight,
            source: .weather
        ))]
        let forecast = (0 ... 30).map { (hour: Int) -> PressureReading in
            PressureReading(
                pressure: Measurement(value: 1_013 - Double(hour) * 0.25, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .forecast
            )
        }
        let expectedHour = midnight
        let expectedPressure = TrainingExample.ChangesAhead(sixHourChange: -1.5, twelveHourChange: -3, twentyFourHourChange: -6)
        let expectedLow = TrainingExample.LowAhead(change: -6, hoursToLow: 24)

        let sut = try TrainingSet(
            entries: history,
            migraineStarts: [],
            hours: now.addingTimeInterval(-3 * 3_600) ..< now.addingTimeInterval(1),
            forecast: forecast
        )

        #expect(sut.examples.last?.hour == expectedHour)
        #expect(sut.examples.last?.features.forecast.pressure == expectedPressure)
        #expect(sut.examples.last?.features.forecast.pressureLow == expectedLow)
    }

    // The same reading and a forecast that starts at the hour holding now, 2 or 3: hour 1, and hour 2
    // with now at 3, behind now and after the reading, are in neither, so the low isn't read through
    // them and stays missing, while the changes over 6, 12 and 24 hours, which read hours the
    // forecast gives, are known.
    @Test(arguments: [130, 180])
    func anHourNeitherTheHistoryNorTheForecastGivesLeavesTheLowAheadMissing(minutesOld: Int) throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let now = midnight.addingTimeInterval(Double(minutesOld) * 60)
        let history = [PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_013, unit: .hectopascals),
            timestamp: midnight,
            source: .weather
        ))]
        let forecast = (minutesOld / 60 ... 30).map { (hour: Int) -> PressureReading in
            PressureReading(
                pressure: Measurement(value: 1_013 - Double(hour) * 0.25, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .forecast
            )
        }
        let expectedPressure = TrainingExample.ChangesAhead(sixHourChange: -1.5, twelveHourChange: -3, twentyFourHourChange: -6)

        let sut = try TrainingSet(
            entries: history,
            migraineStarts: [],
            hours: now.addingTimeInterval(-3 * 3_600) ..< now.addingTimeInterval(1),
            forecast: forecast
        )

        #expect(sut.examples.last?.features.forecast.pressure == expectedPressure)
        #expect(sut.examples.last?.features.forecast.pressureLow == nil)
    }

    // What follows an hour is weather alone: the same history with migraines or without gives the
    // same features after each hour.
    @Test func migrainesChangeNothingOfWhatFollowsAnHour() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = (0 ... 48).map { (hour: Int) -> PressureHistoryEntry in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_000 + Double(hour % 7), unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather
            ))
        }
        let hours = midnight ..< midnight.addingTimeInterval(24 * 3_600)

        let without = try TrainingSet(entries: entries, migraineStarts: [], hours: hours)
        let with = try TrainingSet(entries: entries, migraineStarts: [midnight.addingTimeInterval(5 * 3_600)], hours: hours)

        #expect(without.examples.map(\.features) == with.examples.map(\.features))
        #expect(without.examples.map(\.label) != with.examples.map(\.label))
    }

    // Against a naive reference: random hours of the history and the forecast, each hour's pressure
    // from the history where it has one and from the forecast where it doesn't, the changes and the
    // low read off that array directly.
    @Test("What follows each hour is the reference's", .tags(.randomized))
    func whatFollowsEachHourIsTheReferences() async throws {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 50, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let span = 60
            let history = (0 ..< span).map { _ in generator.bernoulli(0.7) ? Double(generator.integer(in: 3_960 ... 4_080)) / 4 : nil }
            let forecast = (0 ..< span).map { _ in generator.bernoulli(0.5) ? Double(generator.integer(in: 3_960 ... 4_080)) / 4 : nil }
            let entries = history.enumerated().compactMap { hour, value in
                value.map {
                    PressureHistoryEntry.reading(PressureReading(
                        pressure: Measurement(value: $0, unit: .hectopascals),
                        timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                        source: .weather
                    ))
                }
            }
            let readings = forecast.enumerated().compactMap { hour, value in
                value.map {
                    PressureReading(
                        pressure: Measurement(value: $0, unit: .hectopascals),
                        timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                        source: .forecast
                    )
                }
            }
            func level(_ hour: Int) -> Double? {
                hour < span ? history[hour] ?? forecast[hour] : nil
            }
            func expected(_ hour: Int) -> TrainingExample.ForecastFeatures? {
                guard let now = level(hour) else { return nil }
                let laters = (1 ... 24).map { level(hour + $0) }
                var low: TrainingExample.LowAhead?
                if laters.allSatisfy({ $0 != nil }) {
                    let values = laters.compactMap(\.self)
                    let lowest = values.min() ?? now
                    low = TrainingExample.LowAhead(change: lowest - now, hoursToLow: (values.firstIndex(of: lowest) ?? 0) + 1)
                }
                return TrainingExample.ForecastFeatures(
                    pressure: .init(
                        sixHourChange: level(hour + 6).map { $0 - now },
                        twelveHourChange: level(hour + 12).map { $0 - now },
                        twentyFourHourChange: level(hour + 24).map { $0 - now }
                    ),
                    pressureLow: low
                )
            }

            let hours = midnight ..< midnight.addingTimeInterval(Double(span) * 3_600)
            let sut = try? TrainingSet(entries: entries, migraineStarts: [], hours: hours, forecast: readings)

            for example in sut?.examples ?? [] {
                let hour = Int(example.hour.timeIntervalSince(midnight) / 3_600)
                #expect(example.features.forecast == expected(hour), "seed \(seed), hour \(hour)")
            }
            #expect(sut?.examples.count == history.compactMap(\.self).count, "seed \(seed)")
        }
    }
}
