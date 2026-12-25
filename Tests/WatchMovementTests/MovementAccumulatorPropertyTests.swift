import Foundation
import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing
@testable import WatchMovement

@Suite(.timeLimit(.minutes(1)))
struct MovementAccumulatorPropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message. Samples fall
    // anywhere from a minute before the hour to a minute after it, in any order, about gravity by a
    // spread drawn for each run, so still minutes and moving ones both come up, on a grid of
    // billionths, so none stands exactly at the still threshold, where rounding would decide. The reference keeps
    // every sample and works each figure out from the lists.
    @Test("Any samples in any order give the figures worked out from all of them at once", .tags(.randomized))
    func anySamplesGiveTheFiguresOfAReferenceThatKeepsThemAll() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let start = Date(timeIntervalSince1970: 1_797_379_200)
            let spread = generator.integer(in: 1 ... 60)
            let samples = (0 ..< generator.integer(in: 0 ... 400)).map { _ -> (offset: Double, z: Double) in
                let offset = Double(generator.integer(in: -240 ... 3_660 * 4)) / 4
                return (offset, 1 + Double(generator.integer(in: -spread * 1_000_000 ... spread * 1_000_000)) / 1_000_000_000)
            }
            let inHour = samples.filter { $0.offset >= 0 && $0.offset < 3_600 }
            let minutes = Dictionary(grouping: inHour) { Int($0.offset / 60) }.values.map { $0.map(\.z) }
            let stillMinutes = minutes.filter { sizes in
                let mean = sizes.reduce(0, +) / Double(sizes.count)
                let variance = sizes.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(sizes.count)
                return variance.squareRoot() < 0.013
            }.count
            let expectedMovement = inHour.map { max($0.z - 1, 0) }.reduce(0, +) / Double(max(inHour.count, 1)) * 1_000
            let expectedSeconds = Set(inHour.map { Int($0.offset) }).count

            var sut = MovementAccumulator(hourStarting: start)
            for sample in samples {
                sut.add(x: 0, y: 0, z: sample.z, at: start.addingTimeInterval(sample.offset))
            }
            let actual = sut.hour

            #expect((actual == nil) == inHour.isEmpty, "seed \(seed)")
            if let actual {
                #expect(actual.start == start, "seed \(seed)")
                #expect(actual.recordedSeconds == expectedSeconds, "seed \(seed)")
                #expect(actual.stillMinutes == stillMinutes, "seed \(seed)")
                #expect(actual.isWorn == (stillMinutes < minutes.count), "seed \(seed)")
                #expect(abs(actual.meanMovement - expectedMovement) < 1e-9, "seed \(seed)")
            }
        }
    }
}
