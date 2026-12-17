// A property test against a naive reference for the prefix the shared Keychain group is named with:
// for any name, the prefix is its first dot-separated component when the name has a dot and that
// component isn't empty, and none otherwise. Self-contained; see SharedKeychainQueryTests beside it.

import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing
import WatchTransfer

@Suite("WatchTransfer: the shared Keychain group's prefix")
struct SharedKeychainPropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds`
    // for `Gen<UInt64>.always(<seed>)`. Draws are append-only: a new field draws last. Names are
    // drawn from a small alphabet with a dot in it, so dots lead, trail and repeat often.
    @Test("The prefix is the name's first component before a dot", .tags(.randomized))
    func thePrefixIsTheFirstComponentBeforeADot() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let alphabet: [Character] = [".", "A", "9", "-", "."]
            let group = String((0 ..< generator.integer(in: 0 ... 12)).map { _ in
                alphabet[generator.integer(in: 0 ... alphabet.count - 1)]
            })
            let components = group.split(separator: ".", omittingEmptySubsequences: false)
            let expected = components.count > 1 && !components[0].isEmpty ? String(components[0]) : nil

            let actual = _SharedKeychain.prefix(ofAccessGroup: group)

            #expect(actual == expected, "seed \(seed)")
        }
    }
}
