// Property tests: any timelines, migraines and dates give the moments a naive reference gives, and
// any run of actions gives the scrub a plain state machine gives. Each test is self-contained; see
// PressureMomentsTests.swift and TimelineScrubTests.swift for hand-worked cases.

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

@Suite("PressureTimelineModule: moment properties", .timeLimit(.minutes(1)))
struct PressureMomentsPropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds`
    // for `Gen<UInt64>.always(<seed>)`. Draws are append-only: a new field draws last.
    // Readings fall on whole seconds over six hours, ten days or three years, so the two sources'
    // widths differ, lines break, and the moments run from a minute to several days; migraines and
    // the dates asked about fall anywhere around them, past both ends included.
    @Test("Any timelines and dates give the moments a naive reference gives", .tags(.randomized))
    func anyTimelinesMatchTheReference() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 300, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let spans = [6 * 3_600, 10 * 86_400, 3 * 365 * 86_400]
            let span = spans[generator.integer(in: 0 ... 2)]
            let entries = (0 ..< generator.integer(in: 0 ... 40)).map { _ in
                PressureHistoryEntry.reading(PressureReading(
                    pressure: Measurement(value: Double(generator.integer(in: 100_000 ... 100_800)) / 100, unit: .hectopascals),
                    timestamp: midnight + Double(generator.integer(in: 0 ... span)),
                    source: generator.bernoulli(0.5) ? .weather : .barometer
                ))
            }
            let migraines = (0 ..< generator.integer(in: 0 ... 4)).map { _ in
                midnight + Double(generator.integer(in: -span / 4 ... span + span / 4))
            }
            let dates = (0 ..< 10).map { _ in
                midnight + Double(generator.integer(in: -span / 2 ... span + span / 2)) + (generator.bernoulli(0.5) ? 0.5 : 0)
            }
            let unit: PressureUnit = generator.bernoulli(0.5) ? .hectopascals : .inchesOfMercury
            let timelines = [PressureSource.weather, .barometer].map { PressureTimeline(entries: entries, source: $0, unit: unit) }
            let expected = ReferenceMoments(timelines: timelines, migraines: migraines)

            let sut = PressureMoments(timelines: timelines, migraines: migraines)

            #expect(sut.width == expected.width, "seed \(seed)")
            #expect(sut.span == expected.span, "seed \(seed)")
            for date in dates {
                let actual = sut.moment(at: date)
                let reference = expected.moment(at: date)
                #expect(actual?.interval == reference?.interval, "seed \(seed)")
                #expect(actual?.migraines == reference?.migraines, "seed \(seed)")
                #expect(actual?.isGapEdge == reference?.isGapEdge, "seed \(seed)")
                #expect(actual?.readings.map(\.source) == reference.map { _ in [.weather, .barometer] }, "seed \(seed)")
                for (reading, (pressure, change)) in zip(actual?.readings ?? [], reference?.readings ?? []) {
                    #expect(reading.pressure.map { abs($0.value - (pressure ?? .nan)) <= 1e-9 * abs($0.value) } ?? (pressure == nil), "seed \(seed)")
                    #expect(reading.threeHourChange.map { abs($0.value - (change ?? .nan)) <= 1e-9 } ?? (change == nil), "seed \(seed)")
                    #expect(reading.pressure.map { $0.unit == unit.dimension } ?? true, "seed \(seed)")
                }
            }
        }
    }

    // Each action is a drag to a date anywhere around the moments, a lift, a step of up to three
    // either way, or a clear, over moments that are sometimes empty.
    @Test("Any run of actions gives the scrub a plain state machine gives", .tags(.randomized))
    func anyActionsMatchTheReference() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 300, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let hours = generator.integer(in: 0 ... 8)
            let entries = (0 ..< hours).filter { _ in generator.bernoulli(0.8) }.map { hour in
                PressureHistoryEntry.reading(PressureReading(
                    pressure: Measurement(value: 1_010 + Double(hour), unit: .hectopascals),
                    timestamp: midnight + Double(hour) * 3_600,
                    source: .weather
                ))
            }
            let migraines = (0 ..< generator.integer(in: 0 ... 3)).map { _ in midnight + Double(generator.integer(in: 0 ... 8 * 3_600)) }
            let timeline = PressureTimeline(entries: entries, source: .weather, unit: .hectopascals)
            let moments = PressureMoments(timelines: [timeline], migraines: migraines)
            let actions: [TimelineScrub.Action] = (0 ..< 30).map { _ in
                switch generator.integer(in: 0 ... 3) {
                case 0: .drag(midnight + Double(generator.integer(in: -3 * 3_600 ... 11 * 3_600)))
                case 1: .lift
                case 2: .step(generator.integer(in: -3 ... 3))
                default: .clear
                }
            }

            var sut = TimelineScrub()
            var reference = ReferenceScrub()
            for action in actions {
                sut = sut.applying(action, over: moments)
                reference.apply(action, entries: entries, migraines: migraines)

                #expect(sut.phase == reference.phase, "seed \(seed)")
                #expect(sut.pulse.count == reference.count, "seed \(seed)")
                #expect(sut.pulse.feedback == reference.feedback, "seed \(seed)")
            }
        }
    }
}

/// The moments worked out the slow, obvious way: every timeline's points walked for each date,
/// the moment's start found by counting whole widths, and a gap's edge read from the segments.
private struct ReferenceMoments {
    let width: TimeInterval?
    let span: DateInterval?
    let timelines: [PressureTimeline]
    let migraines: [Date]

    init(timelines: [PressureTimeline], migraines: [Date]) {
        self.timelines = timelines
        self.migraines = migraines
        let widths = timelines.filter { !$0.segments.isEmpty }.map(\.bucketWidth)
        let times = timelines.flatMap { $0.segments.flatMap(\.points).map(\.time) } + migraines
        guard let width = widths.max(), let first = times.min(), let last = times.max() else {
            width = nil
            span = nil
            return
        }
        self.width = width
        let start = Self.start(of: first, width: width)
        span = DateInterval(start: start, end: Self.start(of: last, width: width) + width)
    }

    /// A moment as the reference works it out: each reading a pressure and a change, either missing.
    struct Moment {
        let interval: DateInterval
        let migraines: [Date]
        let isGapEdge: Bool
        let readings: [(Double?, Double?)]
    }

    func moment(at date: Date) -> Moment? {
        guard let width, let span else {
            return nil
        }
        var start = Self.start(of: date, width: width)
        if start < span.start {
            start = span.start
        }
        if start >= span.end {
            start = span.end - width
        }
        let end = start + width
        func mean(_ timeline: PressureTimeline, from: Date, to: Date) -> Double? {
            let values = timeline.segments.flatMap(\.points).filter { $0.time >= from && $0.time < to }.map(\.pressure.value)
            return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
        }
        let readings = timelines.map { timeline -> (Double?, Double?) in
            let now = mean(timeline, from: start, to: end)
            let before = mean(timeline, from: start - 10_800, to: end - 10_800)
            guard let now, let before, width <= 10_800 else {
                return (now, nil)
            }
            return (now, now - before)
        }
        let isGapEdge = timelines.contains { timeline in
            let segments = timeline.segments
            return segments.indices.contains { index in
                let inside = { (point: PressureTimeline.Point?) in point.map { $0.time >= start && $0.time < end } ?? false }
                return (index > 0 && inside(segments[index].points.first))
                    || (index < segments.count - 1 && inside(segments[index].points.last))
            }
        }
        return Moment(
            interval: DateInterval(start: start, duration: width),
            migraines: migraines.filter { $0 >= start && $0 < end }.sorted(),
            isGapEdge: isGapEdge,
            readings: readings
        )
    }

    private static func start(of date: Date, width: TimeInterval) -> Date {
        Date(timeIntervalSinceReferenceDate: floor(date.timeIntervalSinceReferenceDate / width) * width)
    }
}

/// The scrub as a plain state machine over hourly moments: the hour of each drag, steps counted in
/// hours and held to the first and last, and a pulse counted by hand.
private struct ReferenceScrub {
    var phase = TimelineScrub.Phase.idle
    var count = 0
    var feedback: PressureMoment.Feedback?

    var selected: Date? {
        switch phase {
        case .idle: nil
        case .scrubbing(let date), .held(let date): date
        }
    }

    mutating func apply(_ action: TimelineScrub.Action, entries: [PressureHistoryEntry], migraines: [Date]) {
        // Migraines stretch the moments but make none without a reading.
        let times = entries.isEmpty ? [] : entries.map(\.timestamp) + migraines
        guard let first = times.min().map(hour), let last = times.max().map(hour) else {
            if action == .clear {
                phase = .idle
            }
            return
        }
        switch action {
        case .drag(let date):
            let target = min(max(hour(date), first), last)
            if target != selected {
                count += 1
                feedback = feedback(at: target, entries: entries, migraines: migraines)
            }
            phase = .scrubbing(target)
        case .lift:
            if case .scrubbing(let date) = phase {
                phase = .held(date)
            }
        case .step(let steps):
            guard steps != 0 else { return }
            let from = selected ?? (steps > 0 ? first - 3_600 : last + 3_600)
            phase = .held(min(max(from + Double(steps) * 3_600, first), last))
        case .clear:
            phase = .idle
        }
    }

    /// An impact for an hour holding a migraine, or a point next to an hour with none that isn't the
    /// line's own first or last; a selection otherwise.
    private func feedback(at target: Date, entries: [PressureHistoryEntry], migraines: [Date]) -> PressureMoment.Feedback {
        let hasMigraine = migraines.contains { hour($0) == target }
        let pointHours = Set(entries.map { hour($0.timestamp) })
        let previousMissing = !pointHours.contains(target - 3_600)
        let nextMissing = !pointHours.contains(target + 3_600)
        let isEdge = pointHours.contains(target)
            && ((previousMissing && target != pointHours.min()) || (nextMissing && target != pointHours.max()))
        return hasMigraine || isEdge ? .impact : .selection
    }

    private func hour(_ date: Date) -> Date {
        Date(timeIntervalSinceReferenceDate: floor(date.timeIntervalSinceReferenceDate / 3_600) * 3_600)
    }
}
