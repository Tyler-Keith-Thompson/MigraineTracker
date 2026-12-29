import Foundation
import Generators
import HealthService
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing
@testable import HealthTimelineModule

// Any samples give the nights and days a naive reference gives: sessions found by joining every pair of
// records under two hours apart until none changes, the time asleep counted minute by minute, and days
// and weeks told by the calendar's components rather than its intervals. What is usual is found by stepping
// back a day at a time and halving the sorted values from both ends.
@Suite("HealthTimelineModule: properties", .timeLimit(.minutes(1)))
struct HealthTimelinePropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds`
    // for `Gen<UInt64>.always(<seed>)`. Draws are append-only: a new field draws last.
    @Test("Any samples give the marks a naive reference gives", .tags(.randomized))
    func anySamplesMatchTheReference() async throws {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        // New York, whose clocks go back on November 1, inside the spans below.
        let zone = try #require(TimeZone(identifier: "America/New_York"))
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = zone
            calendar.firstWeekday = generator.bernoulli(0.5) ? 1 : 2
            // Up to November 10, 2026, on any minute; a few days, or past the 92.
            let now = Date(timeIntervalSince1970: 1_794_286_800 - Double(generator.integer(in: 0 ... 1_440)) * 60)
            let length = generator.bernoulli(0.5) ? generator.integer(in: 1 ... 12 * 1_440) : generator.integer(in: 93 * 1_440 ... 100 * 1_440)
            let span = DateInterval(start: now.addingTimeInterval(-Double(length) * 60), end: now)
            func samples(count: Int, longest: Int) -> [HealthSample] {
                (0 ..< count).map { _ in
                    // From three days before the span to half a day past it, most in its last two weeks.
                    let reach = generator.bernoulli(0.7) ? min(length, 14 * 1_440) : length
                    let start = now.addingTimeInterval(-Double(generator.integer(in: -720 ... reach + 3 * 1_440)) * 60)
                    let minutes = generator.bernoulli(0.03) ? -10 : generator.integer(in: 0 ... longest)
                    let value = generator.bernoulli(0.03) ? Double.nan : Double(generator.integer(in: 10 ... 120))
                    return HealthSample(start: start, end: start.addingTimeInterval(Double(minutes) * 60), value: value)
                }
            }
            // Only what a read of the span to read gives, a record that touches it whole.
            let reading = HealthTimeline.readingInterval(for: span, calendar: calendar)
            // Then more before the span, which only what is usual reads.
            func earlier(count: Int, longest: Int) -> [HealthSample] {
                (0 ..< count).map { _ in
                    let start = span.start.addingTimeInterval(-Double(generator.integer(in: 0 ... 36 * 1_440)) * 60)
                    let end = start.addingTimeInterval(Double(generator.integer(in: 0 ... longest)) * 60)
                    return HealthSample(start: start, end: end, value: Double(generator.integer(in: 10 ... 120)))
                }
            }
            let recentSleep = samples(count: generator.integer(in: 0 ... 40), longest: 300)
            let recentHeart = samples(count: generator.integer(in: 0 ... 40), longest: 60)
            let sleep = (recentSleep + earlier(count: generator.integer(in: 0 ... 40), longest: 300)).filter { $0.end >= reading.start }
            let heart = (recentHeart + earlier(count: generator.integer(in: 0 ... 40), longest: 60)).filter { $0.end >= reading.start }
            let expectedNights = Self.byGrain(Self.nights(sleep, now: now, in: calendar), span: span, in: calendar)
            let expectedDays = Self.byGrain(Self.days(heart, now: now, in: calendar), span: span, in: calendar)

            let sut = HealthTimeline(HealthSamples([.sleep: sleep, .heartRateVariability: heart]), over: span, calendar: calendar)

            #expect(sut.nights.map { Expected($0, in: calendar) } == expectedNights, "seed \(seed)")
            #expect(sut.heartRateVariability.map { Expected($0, in: calendar) } == expectedDays, "seed \(seed)")
            #expect(reading.start <= span.start && reading.end == span.end, "seed \(seed)")
        }
    }

    /// A mark as the reference tells it: the first day it stands for, its value and what was usual.
    private struct Expected: Equatable {
        let day: DateComponents
        let value: Double
        let usual: Double?

        init(day: DateComponents, value: Double, usual: Double?) {
            self.day = day
            self.value = value
            self.usual = usual
        }

        init(_ mark: HealthTimeline.Mark, in calendar: Calendar) {
            self.init(day: calendar.dateComponents([.year, .month, .day], from: mark.days.start), value: mark.value, usual: mark.usual)
        }
    }

    private static func valid(_ samples: [HealthSample], before now: Date) -> [HealthSample] {
        samples.filter { !$0.value.isNaN && $0.end >= $0.start && $0.start < now }
    }

    /// Each day's longest session, in hours, the later of a tie.
    private static func nights(_ samples: [HealthSample], now: Date, in calendar: Calendar) -> [DateComponents: Double] {
        let records = valid(samples, before: now).map { (start: $0.start, end: min($0.end, now)) }
        var session = Array(records.indices)
        var changed = true
        while changed {
            changed = false
            for one in records.indices {
                for other in records.indices where session[other] > session[one] {
                    let apart = max(records[one].start, records[other].start).timeIntervalSince(min(records[one].end, records[other].end))
                    if apart < 7_200 {
                        session[other] = session[one]
                        changed = true
                    }
                }
            }
        }
        var longest: [DateComponents: (minutes: Int, end: Date)] = [:]
        for members in Dictionary(grouping: records.indices, by: { session[$0] }).values {
            var minutes: Set<Int> = []
            for member in members {
                let start = Int(records[member].start.timeIntervalSince1970 / 60)
                minutes.formUnion(start ..< Int(records[member].end.timeIntervalSince1970 / 60))
            }
            let end = members.map { records[$0].end }.max() ?? now
            let day = calendar.dateComponents([.year, .month, .day], from: end)
            guard !minutes.isEmpty else { continue }
            if let held = longest[day], (held.minutes, held.end) > (minutes.count, end) { continue }
            longest[day] = (minutes.count, end)
        }
        return longest.mapValues { Double($0.minutes * 60) / 3_600 }
    }

    /// Each day's mean.
    private static func days(_ samples: [HealthSample], now: Date, in calendar: Calendar) -> [DateComponents: Double] {
        var sums: [DateComponents: (sum: Double, count: Double)] = [:]
        for sample in valid(samples, before: now) {
            let day = calendar.dateComponents([.year, .month, .day], from: sample.start)
            let held = sums[day] ?? (0, 0)
            sums[day] = (held.sum + sample.value, held.count + 1)
        }
        return sums.mapValues { $0.sum / $0.count }
    }

    /// The days from the one 24 hours before the span, or each week's mean from the week it starts in.
    private static func byGrain(_ days: [DateComponents: Double], span: DateInterval, in calendar: Calendar) -> [Expected] {
        let dated = days.compactMap { day, value in calendar.date(from: day).map { (date: $0, value: value) } }.sorted { $0.date < $1.date }
        func day(_ date: Date) -> DateComponents { calendar.dateComponents([.year, .month, .day], from: date) }
        func usual(before date: Date) -> Double? {
            var values = (1 ... 30).compactMap { back in calendar.date(byAdding: .day, value: -back, to: date).flatMap { days[day($0)] } }.sorted()
            guard values.count >= 7 else { return nil }
            while values.count > 2 { values = Array(values.dropFirst().dropLast()) }
            return values.reduce(0, +) / Double(values.count)
        }
        if span.duration <= 92 * 86_400 {
            let first = calendar.date(from: day(span.start.addingTimeInterval(-86_400))) ?? span.start
            return dated.filter { $0.date >= first }.map { Expected(day: day($0.date), value: $0.value, usual: usual(before: $0.date)) }
        }
        // The first weekday on or before a date, found by stepping back a day at a time.
        func weekStart(_ date: Date) -> Date {
            var start = calendar.date(from: day(date)) ?? date
            while calendar.component(.weekday, from: start) != calendar.firstWeekday {
                start = calendar.date(byAdding: .day, value: -1, to: start) ?? start.addingTimeInterval(-86_400)
            }
            return start
        }
        let first = weekStart(span.start)
        var weeks: [Date: [Double]] = [:]
        for held in dated where held.date >= first {
            weeks[weekStart(held.date), default: []].append(held.value)
        }
        return weeks.sorted { $0.key < $1.key }.map { week, values in
            Expected(day: day(week), value: values.reduce(0, +) / Double(values.count), usual: usual(before: week))
        }
    }
}
