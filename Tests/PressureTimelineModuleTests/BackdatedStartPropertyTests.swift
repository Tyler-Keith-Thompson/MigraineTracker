// Property tests: any moment, period, clock, pick and log give the start, the range and the nearest
// migraine a naive reference gives. See BackdatedStartTests.swift for hand-worked cases.

import Foundation
import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing
@testable import PressureTimelineModule

@Suite("PressureTimelineModule: backdated start properties", .timeLimit(.minutes(1)))
struct BackdatedStartPropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds`
    // for `Gen<UInt64>.always(<seed>)`. Draws are append-only: a new field draws last.
    // Moments last from a second to a few days and start on any half second, anywhere around the
    // period and now, which a later period start sometimes passes; picks and migraines fall
    // anywhere around them, past both ends included, on whole seconds so ties happen.
    @Test("Any moment, pick and log give what a naive reference gives", .tags(.randomized))
    func anyMomentMatchesTheReference() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 500, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let now = Date(timeIntervalSince1970: 1_797_349_920)
            let widths: [TimeInterval] = [1, 60, 600, 3_599, 3_600, 3_601, 3 * 3_600, 86_400, 3 * 86_400]
            let width = widths[generator.integer(in: 0 ... widths.count - 1)]
            let momentStart = now + Double(generator.integer(in: -16 * 86_400 ... 86_400)) / 2
            let earliest = now + Double(generator.integer(in: -8 * 86_400 ... 3_600))
            let picks = (0 ..< 5).map { _ in now + Double(generator.integer(in: -9 * 86_400 ... 7_200)) }
            let migraines = (0 ..< generator.integer(in: 0 ... 6)).map { _ in
                now + Double(generator.integer(in: -9 * 86_400 ... 7_200))
            }
            let reference = ReferenceBackdate(moment: DateInterval(start: momentStart, duration: width), earliest: earliest, now: now)

            let sut = BackdatedStart(in: DateInterval(start: momentStart, duration: width), notBefore: earliest, now: now)

            #expect(sut.range == reference.range, "seed \(seed)")
            #expect(sut.start == reference.start, "seed \(seed)")
            #expect(sut.range.contains(sut.start), "seed \(seed)")
            #expect(sut.nearestMigraine(among: migraines) == reference.nearest(to: reference.start, among: migraines), "seed \(seed)")
            for pick in picks {
                let actual = sut.moved(to: pick)
                let expectedStart = reference.clamp(pick)
                #expect(actual.start == expectedStart, "seed \(seed)")
                #expect(actual.range == reference.range, "seed \(seed)")
                #expect(actual.nearestMigraine(among: migraines) == reference.nearest(to: expectedStart, among: migraines), "seed \(seed)")
            }
        }
    }
}

/// The backdated start worked out the plain way: by cases, and by sorting every migraine by how far
/// it is.
private struct ReferenceBackdate {
    let range: ClosedRange<Date>
    let start: Date

    init(moment: DateInterval, earliest: Date, now: Date) {
        let lower = earliest > now ? now : earliest
        range = lower ... now
        let base: Date
        if moment.duration > 3_600 {
            base = Date(timeIntervalSinceReferenceDate: moment.start.timeIntervalSinceReferenceDate + moment.duration / 2)
        } else {
            base = moment.start
        }
        let seconds = base.timeIntervalSinceReferenceDate
        let remainder = seconds.truncatingRemainder(dividingBy: 60)
        let minute = Date(timeIntervalSinceReferenceDate: seconds - remainder - (remainder < 0 ? 60 : 0))
        start = minute < lower ? lower : (minute > now ? now : minute)
    }

    func clamp(_ date: Date) -> Date {
        if date < range.lowerBound {
            return range.lowerBound
        }
        if date > range.upperBound {
            return range.upperBound
        }
        return date
    }

    func nearest(to start: Date, among migraines: [Date]) -> Date? {
        let sorted = migraines.sorted { first, second in
            let firstDistance = abs(first.timeIntervalSince1970 - start.timeIntervalSince1970)
            let secondDistance = abs(second.timeIntervalSince1970 - start.timeIntervalSince1970)
            if firstDistance != secondDistance {
                return firstDistance < secondDistance
            }
            return first < second
        }
        guard let first = sorted.first, abs(first.timeIntervalSince1970 - start.timeIntervalSince1970) <= 3_600 else {
            return nil
        }
        return first
    }
}
