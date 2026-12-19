import EnvelopeEncryption
import Foundation
import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing

@Suite(.timeLimit(.minutes(1)))
struct DataKeyringTests {
    @Test func theCurrentKeyIsTheOneWhoseIdentifierComesFirst() throws {
        let keys = [DataKey(), DataKey(), DataKey()]
        let expected = keys.min { $0.identifier.lexicographicallyPrecedes($1.identifier) }

        let actual = try DataKeyring(keys).current

        #expect(actual == expected)
    }

    @Test func oneKeyIsTheCurrentOne() throws {
        let expected = DataKey()

        let actual = try DataKeyring([expected]).current

        #expect(actual == expected)
    }

    @Test func noKeysThrowMissing() {
        let expected = DataKeyError.missing

        let actual = #expect(throws: DataKeyError.self) { try DataKeyring([DataKey]()) }

        #expect(actual == expected)
    }

    @Test func aKeyGivenTwiceIsHeldOnce() throws {
        let key = DataKey()
        let expected = [key]

        let actual = try DataKeyring([key, key]).all

        #expect(actual == expected)
    }

    @Test func everyKeyHeldIsFoundByItsIdentifier() throws {
        let keys = [DataKey(), DataKey()]
        let sut = try DataKeyring(keys)

        let actual = keys.map { sut.key(identifiedBy: $0.identifier) }

        #expect(actual == keys)
    }

    @Test func aKeyNotHeldIsNotFound() throws {
        let sut = try DataKeyring([DataKey()])

        let actual = sut.key(identifiedBy: DataKey().identifier)

        #expect(actual == nil)
    }

    @Test func everyKeyIsListedInTheOrderOfTheirIdentifiers() throws {
        let keys = [DataKey(), DataKey(), DataKey(), DataKey()]
        let expected = keys.sorted { $0.identifier.lexicographicallyPrecedes($1.identifier) }

        let actual = try DataKeyring(keys).all

        #expect(actual == expected)
    }

    // propertyCheck supplies only the seed; the order the keys arrive in, and which arrive twice,
    // are drawn from a SwiftPRNG generator through its platform-stable draws, so a failure replays
    // from the seed in its message. The keys come from the system's random source, which no seed
    // reaches; the property holds for every set of keys. Against a naive reference: the smallest
    // identifier of the keys before they were shuffled.
    @Test("Every device holding the same keys picks the same current one", .tags(.randomized))
    func theCurrentKeyIsTheSameWhateverOrderTheKeysArriveIn() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 100, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let keys = (0 ..< generator.integer(in: 1 ... 8)).map { _ in DataKey() }
            var remaining = keys
            var arrived: [DataKey] = []
            while !remaining.isEmpty {
                let key = remaining.remove(at: generator.integer(in: 0 ..< remaining.count))
                arrived.append(key)
                if generator.bernoulli(0.25) {
                    arrived.insert(key, at: generator.integer(in: 0 ... arrived.count))
                }
            }
            let expected = keys.min { $0.identifier.lexicographicallyPrecedes($1.identifier) }

            let actual = try? DataKeyring(arrived).current

            #expect(actual == expected, "seed \(seed)")
        }
    }
}
