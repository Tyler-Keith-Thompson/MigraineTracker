import Foundation
import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing
@testable import UsageAnalytics

// Pure: the timeline the encoder looks each record up in, and the session rule. Times are whole
// seconds since 1970, which a Double holds exactly.
@Suite
struct AnonymousIDTimelineTests {
    @Test func aRecordBelongsToTheLatestPeriodBegunAtOrBeforeItAndToNoneBeforeTheFirst() throws {
        let first = try #require(UUID(uuidString: "8B1E2D44-5F3A-4C6B-9D7E-0A1B2C3D4E5F"))
        let second = try #require(UUID(uuidString: "11111111-2222-4333-8444-555555555555"))
        let sut = AnonymousIDTimeline()
            .starting(first, at: Date(timeIntervalSince1970: 100))
            .starting(second, at: Date(timeIntervalSince1970: 200))
        let expected: [UUID?] = [nil, first, first, second, second]

        let actual = [99, 100, 199, 200, 1_000].map { sut.period(at: Date(timeIntervalSince1970: $0))?.id }

        #expect(actual == expected)
    }

    @Test func anEmptyTimelineHasNoPeriodAndNoCurrentIdentifier() {
        let sut = AnonymousIDTimeline()

        #expect(sut.period(at: .distantFuture) == nil)
        #expect(sut.current == nil)
        #expect(sut.latestStart == nil)
    }

    @Test func onlyAChangeStartsAPeriod() throws {
        let id = try #require(UUID(uuidString: "8B1E2D44-5F3A-4C6B-9D7E-0A1B2C3D4E5F"))
        let sharing = AnonymousIDTimeline().starting(id, at: Date(timeIntervalSince1970: 100))
        let off = sharing.starting(nil, at: Date(timeIntervalSince1970: 200))

        #expect(AnonymousIDTimeline().starting(nil, at: Date(timeIntervalSince1970: 100)) == AnonymousIDTimeline())
        #expect(sharing.starting(id, at: Date(timeIntervalSince1970: 150)) == sharing)
        #expect(off.starting(nil, at: Date(timeIntervalSince1970: 300)) == off)
        #expect(off.periods.count == 2)
        #expect(off.current == nil)
    }

    @Test func aNewIdentifierNotesWhenTheLastOneBeforeItStoppedBeingUsed() throws {
        let first = try #require(UUID(uuidString: "8B1E2D44-5F3A-4C6B-9D7E-0A1B2C3D4E5F"))
        let second = try #require(UUID(uuidString: "11111111-2222-4333-8444-555555555555"))
        let third = try #require(UUID(uuidString: "66666666-7777-4888-8999-AAAAAAAAAAAA"))
        let expected: [Date?] = [nil, Date(timeIntervalSince1970: 200), nil, Date(timeIntervalSince1970: 300)]

        let sut = AnonymousIDTimeline()
            .starting(first, at: Date(timeIntervalSince1970: 100))
            .starting(second, at: Date(timeIntervalSince1970: 200))
            .starting(nil, at: Date(timeIntervalSince1970: 300))
            .starting(third, at: Date(timeIntervalSince1970: 400))

        #expect(sut.periods.map(\.earlierIDEnded) == expected)
        #expect(sut.current == third)
        #expect(sut.latestStart == Date(timeIntervalSince1970: 400))
    }

    @Test func pastItsCapacityTheOldestPeriodsGo() {
        let ids = (0 ... AnonymousIDTimeline.capacity).map { _ in UUID() }
        let expected = Array(ids.dropFirst())

        let sut = ids.enumerated().reduce(AnonymousIDTimeline()) { timeline, drawn in
            timeline.starting(drawn.element, at: Date(timeIntervalSince1970: Double(drawn.offset)))
        }

        #expect(sut.periods.compactMap(\.id) == expected)
        #expect(sut.period(at: Date(timeIntervalSince1970: 0)) == nil)
    }

    // The session's start is its first 48 bits in Unix milliseconds; 1,000,000 ms is the second the
    // earlier identifier ended.
    @Test func aSessionBegunByTheTimeTheEarlierIdentifierEndedIsntCarried() throws {
        func session(startingAt milliseconds: UInt64, version: UInt8 = 0x70) -> UUID {
            let byte = { (shift: UInt64) in UInt8(truncatingIfNeeded: milliseconds >> shift) }
            return UUID(uuid: (
                byte(40), byte(32), byte(24), byte(16), byte(8), byte(0), version | 0x0D, 0x3E,
                0x8F, 0x10, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66
            ))
        }
        let ended = Date(timeIntervalSince1970: 1_000.0005)
        let sut = AnonymousIDTimeline.Period(start: Date(timeIntervalSince1970: 1_000.5), id: UUID(), earlierIDEnded: ended)
        let first = AnonymousIDTimeline.Period(start: .distantPast, id: UUID(), earlierIDEnded: nil)

        #expect(sut.carries(session: session(startingAt: 999_999)) == false)
        #expect(sut.carries(session: session(startingAt: 1_000_000)) == false)
        #expect(sut.carries(session: session(startingAt: 1_000_001)))
        #expect(sut.carries(session: session(startingAt: 2_000_000, version: 0x40)) == false)
        #expect(first.carries(session: session(startingAt: 0)))
        #expect(first.carries(session: session(startingAt: 0, version: 0x40)))
    }

    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message.
    @Test("A record belongs to the period a naive search finds", .tags(.randomized))
    func periodMatchesTheReference() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            var starts: [Double] = []
            var timeline = AnonymousIDTimeline()
            var time = 0
            for _ in 0 ..< generator.integer(in: 0 ... 10) {
                time += generator.integer(in: 1 ... 5)
                let id = generator.bernoulli(0.3) ? nil : UUID()
                let next = timeline.starting(id, at: Date(timeIntervalSince1970: Double(time)))
                if next != timeline {
                    starts.append(Double(time))
                }
                timeline = next
            }
            let date = Double(generator.integer(in: 0 ... 60))

            let actual = timeline.period(at: Date(timeIntervalSince1970: date))?.start

            let expected = starts.filter { $0 <= date }.max().map { Date(timeIntervalSince1970: $0) }
            #expect(actual == expected, "seed \(seed)")
        }
    }
}
