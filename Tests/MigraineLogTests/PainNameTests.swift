import Foundation
import Generators
import MigraineLog
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing

struct PainNameTests {
    @Test func aNameIsTrimmedOfSpacesAndLineBreaksAtItsEnds() throws {
        let expected = "Sinus pain"

        let actual = try PainName("  \tSinus pain \n").description

        #expect(actual == expected)
    }

    @Test func spacesInsideANameAreKept() throws {
        let expected = "Jaw  ache"

        let actual = try PainName("Jaw  ache").description

        #expect(actual == expected)
    }

    @Test(arguments: ["", " ", "\n\t "])
    func aNameThatIsEmptyOnceTrimmedThrowsEmpty(text: String) {
        let expected = InvalidPainName.empty

        #expect(throws: expected) { try PainName(text) }
    }

    @Test func aNameOf64BytesIsKept() throws {
        let text = String(repeating: "a", count: 64)
        let expected = text

        let actual = try PainName(text).description

        #expect(actual == expected)
    }

    @Test func aNameOf65BytesThrowsTooLong() {
        let text = String(repeating: "a", count: 65)
        let expected = InvalidPainName.tooLong

        #expect(throws: expected) { try PainName(text) }
    }

    // "é" takes two bytes of UTF-8, so 32 of them fill the 64 and 33 go past.
    @Test func theLimitCountsBytesOfUTF8RatherThanCharacters() throws {
        let fits = String(repeating: "é", count: 32)
        let tooLong = String(repeating: "é", count: 33)
        let expected = InvalidPainName.tooLong

        let kept = try PainName(fits).description

        #expect(kept == fits)
        #expect(throws: expected) { try PainName(tooLong) }
    }

    // Spaces past the limit are trimmed before the limit is checked.
    @Test func spacesTrimmedAreNotCountedTowardTheLimit() throws {
        let name = String(repeating: "a", count: 64)
        let expected = name

        let actual = try PainName("   \(name)   ").description

        #expect(actual == expected)
    }

    @Test func theLimitIs64Bytes() {
        let expected = 64

        let actual = PainName.maximumByteCount

        #expect(actual == expected)
    }

    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message.
    @Test("A name is kept exactly when the naive check passes", .tags(.randomized))
    func aNameIsKeptExactlyWhenTheNaiveCheckPasses() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let alphabet: [Character] = [" ", "\n", "\t", "a", "Z", "é", "日", "🙂"]
            let text = String((0 ..< generator.integer(in: 0 ... 40)).map { _ in alphabet[generator.integer(in: 0 ... alphabet.count - 1)] })
            // The reference: drop spaces, tabs and line breaks from both ends one at a time.
            var trimmed = Substring(text)
            while let first = trimmed.first, first.isWhitespace { trimmed.removeFirst() }
            while let last = trimmed.last, last.isWhitespace { trimmed.removeLast() }
            let expected: Result<String, InvalidPainName> = trimmed.isEmpty
                ? .failure(.empty)
                : trimmed.utf8.count > 64 ? .failure(.tooLong) : .success(String(trimmed))

            let actual: Result<String, InvalidPainName>
            do throws(InvalidPainName) {
                actual = .success(try PainName(text).description)
            } catch {
                actual = .failure(error)
            }

            #expect(actual == expected, "seed \(seed)")
        }
    }
}
