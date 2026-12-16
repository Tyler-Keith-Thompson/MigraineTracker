// Property tests against a naive reference: whatever the message and authenticated data, opening
// what was sealed gives the message back, and a sealed message with any one bit flipped doesn't
// open. Each test is self-contained; see DataKeyTests.swift.

import EnvelopeEncryption
import Foundation
import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing

@Suite("EnvelopeEncryption: properties", .timeLimit(.minutes(1)))
struct DataKeyPropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds`
    // for `Gen<UInt64>.always(<seed>)` (not `.fixedSeed`, which replays swift-property-based's own
    // generator and changes between its releases). Draws are append-only: a new field draws last.
    // The key itself comes from the system's random source, which no seed reaches; the property
    // holds for every key.
    @Test("What is sealed opens to the message", .tags(.randomized))
    func whatIsSealedOpensToTheMessage() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let message = Data((0 ..< generator.integer(in: 0 ... 300)).map { _ in UInt8(generator.integer(in: 0 ... 255)) })
            let authenticatedData = Data((0 ..< generator.integer(in: 0 ... 40)).map { _ in UInt8(generator.integer(in: 0 ... 255)) })
            let expected = message
            let sut = DataKey()

            do {
                let actual = try sut.open(try sut.seal(message, authenticating: authenticatedData), authenticating: authenticatedData)
                #expect(actual == expected, "seed \(seed)")
            } catch {
                Issue.record(error, "seed \(seed)")
            }
        }
    }

    @Test("A sealed message with any bit flipped doesn't open", .tags(.randomized))
    func aSealedMessageWithAnyBitFlippedDoesNotOpen() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let message = Data((0 ..< generator.integer(in: 0 ... 300)).map { _ in UInt8(generator.integer(in: 0 ... 255)) })
            let authenticatedData = Data((0 ..< generator.integer(in: 0 ... 40)).map { _ in UInt8(generator.integer(in: 0 ... 255)) })
            let sut = DataKey()

            do {
                var sealed = try sut.seal(message, authenticating: authenticatedData)
                let offset = generator.integer(in: 0 ..< sealed.count)
                let bit = UInt8(1) << UInt8(generator.integer(in: 0 ... 7))
                sealed[sealed.startIndex + offset] ^= bit
                let tampered = sealed
                let expected = SealingError.cannotOpen
                let actual = #expect(throws: SealingError.self, "seed \(seed)") {
                    try sut.open(tampered, authenticating: authenticatedData)
                }
                #expect(actual == expected, "seed \(seed)")
            } catch {
                Issue.record(error, "seed \(seed)")
            }
        }
    }
}
