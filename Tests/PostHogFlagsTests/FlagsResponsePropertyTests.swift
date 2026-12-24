// Property tests: any answer PostHog could give reads as a naive reference reads it. Each test is
// self-contained; see PostHogVendorAnswerTests.swift for hand-worked cases.

import FeatureFlags
import Foundation
import Generators
import MigraineTrackerTestSupport
@testable import PostHogFlags
import PropertyBased
import Sampling
import Testing

@Suite("PostHogFlags: PostHog's answer", .timeLimit(.minutes(1)))
struct FlagsResponsePropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds`
    // for `Gen<UInt64>.always(<seed>)`. Draws are append-only: a new field draws last.
    @Test("Any answer's flags read as a naive reference reads them", .tags(.randomized))
    func anyAnswerMatchesTheReference() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let flags = (0 ..< generator.integer(in: 0 ... 8)).map { index in
                ReferenceFlag.draw(key: "flag-\(index)", using: &generator)
            }
            let partial = generator.bernoulli(0.5)
            let body: [String: Any] = [
                "flags": Dictionary(uniqueKeysWithValues: flags.map { ($0.key, $0.json) }),
                "errorsWhileComputingFlags": partial
            ]
            let expected = Dictionary(uniqueKeysWithValues: flags.compactMap { flag in
                flag.expected.map { (flag.key, $0) }
            })

            let actual = (try? JSONSerialization.data(withJSONObject: body))
                .flatMap { try? JSONDecoder().decode(FlagsResponse.self, from: $0) }

            #expect(actual?.evaluated == expected, "seed \(seed)")
            #expect(actual?.isPartial == partial, "seed \(seed)")
            #expect(actual?.isQuotaLimited == false, "seed \(seed)")
        }
    }
}

/// A flag of PostHog's answer, drawn at random, beside what the vendor should hold for it, worked out
/// the obvious way.
private struct ReferenceFlag {
    let key: String
    let enabled: Bool
    let variant: String?
    let failed: Bool
    /// The payload's number, written as PostHog writes a payload, or none.
    let payload: Int?

    static func draw(key: String, using generator: inout Xoshiro256StarStar) -> ReferenceFlag {
        let enabled = generator.bernoulli(0.5)
        let variant = generator.bernoulli(0.5) ? "variant-\(generator.integer(in: 0 ... 3))" : nil
        let failed = generator.bernoulli(0.2)
        let payload = generator.bernoulli(0.5) ? generator.integer(in: -1_000 ... 1_000) : nil
        return ReferenceFlag(key: key, enabled: enabled, variant: variant, failed: failed, payload: payload)
    }

    var json: [String: Any] {
        let writtenVariant: Any = if let variant { variant } else { NSNull() }
        let writtenPayload: Any = if let payload { #"{"count":\#(payload)}"# } else { NSNull() }
        return [
            "key": key,
            "enabled": enabled,
            "variant": writtenVariant,
            "failed": failed,
            "metadata": ["payload": writtenPayload]
        ]
    }

    var expected: PostHogFlag? {
        if failed {
            return nil
        }
        let value: FlagValue = if let variant { .string(variant) } else { .bool(enabled) }
        let expectedPayload: FlagValue? = if let payload { .structure(["count": .int(payload)]) } else { nil }
        return PostHogFlag(value: value, payload: expectedPayload)
    }
}
