import Foundation
import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing
@testable import UsageAnalytics

// Pure: the timeline the encoder looks each record up in. Times are whole seconds, which a Double
// holds exactly.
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

    @Test func pastItsCapacityTheOldestPeriodsGo() {
        let ids = (0 ... AnonymousIDTimeline.capacity).map { _ in UUID() }
        let expected = Array(ids.dropFirst())

        let sut = ids.enumerated().reduce(AnonymousIDTimeline()) { timeline, drawn in
            timeline.starting(drawn.element, at: Date(timeIntervalSince1970: Double(drawn.offset)))
        }

        #expect(sut.periods.compactMap(\.id) == expected)
        #expect(sut.period(at: Date(timeIntervalSince1970: 0)) == nil)
    }

    // An earlier version kept, beside each period after the first, when the identifier before it
    // stopped being used; a timeline it kept still reads, the member passed over.
    @Test func aTimelineAnEarlierVersionKeptWithEachIdentifiersPredecessorsEndStillReads() throws {
        let first = try #require(UUID(uuidString: "8B1E2D44-5F3A-4C6B-9D7E-0A1B2C3D4E5F"))
        let second = try #require(UUID(uuidString: "11111111-2222-4333-8444-555555555555"))
        let kept = Data("""
            {"periods":[\
            {"start":100,"id":"8B1E2D44-5F3A-4C6B-9D7E-0A1B2C3D4E5F"},\
            {"start":200,"id":"11111111-2222-4333-8444-555555555555","earlierIDEnded":200}\
            ]}
            """.utf8)
        let expected = AnonymousIDTimeline()
            .starting(first, at: Date(timeIntervalSinceReferenceDate: 100))
            .starting(second, at: Date(timeIntervalSinceReferenceDate: 200))

        let actual = try JSONDecoder().decode(AnonymousIDTimeline.self, from: kept)

        #expect(actual == expected)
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
