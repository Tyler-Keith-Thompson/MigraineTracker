import Foundation
import Generators
import MigraineLog
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing

@Suite
struct PainKindCategoryTests {
    @Test func jointPainAnywhereIsOneCategoryNamedWithNoLocation() {
        let kinds: [PainKind] = [.jointPain(nil), .jointPain(.hands), .jointPain(.knees), .jointPain(.hips), .jointPain(.back), .jointPain(.other)]
        let expectedKind = PainKind.jointPain(nil)

        let actual = Set(kinds.map(\.category))

        #expect(actual.count == 1)
        #expect(actual.first?.kind == expectedKind)
    }

    @Test(arguments: [
        ("Sinus pain", "sinus pain"),
        ("Sinus pain", "SINUS PAIN"),
        ("Sinus pain", "Sinus  pain"),
        ("Sinus pain", "Sinuspain"),
        ("Sinus pain", "sinus\tpain"),
        ("Sinus pain", "sinus\npain"),
        ("Sinus pain", "sinus\u{2028}pain"),
        ("Kiefer Schmerz", "kiefer schmerz")
    ])
    func namesThatDifferOnlyInCaseAndWhitespaceAreOneCategory(first: String, second: String) throws {
        let lhs = PainKind.other(name: try PainName(first)).category
        let rhs = PainKind.other(name: try PainName(second)).category

        #expect(lhs == rhs)
        #expect(lhs.hashValue == rhs.hashValue)
    }

    @Test(arguments: [("Sinus pain", "Sinus pains"), ("Jaw", "Neck")])
    func namesThatDifferOtherwiseAreTwoCategories(first: String, second: String) throws {
        let lhs = PainKind.other(name: try PainName(first)).category
        let rhs = PainKind.other(name: try PainName(second)).category

        #expect(lhs != rhs)
    }

    // A kind the app names is never one the person named, even by the same words.
    @Test func aNamedKindIsNeverOneTheAppNames() throws {
        let named = PainKind.other(name: try PainName("Migraine")).category
        let expected = false

        let actual = named == PainKind.migraine.category

        #expect(actual == expected)
    }

    @Test func aCategoryKeepsTheSpellingOfTheKindItWasMadeFrom() throws {
        let expected = "Sinus  Pain"

        let actual = PainKind.other(name: try PainName("Sinus  Pain")).category.kind.name

        #expect(actual == expected)
    }

    @Test func categoriesSortAsTheKindsAreListedThenByName() throws {
        let zebra = PainKind.other(name: try PainName("Zebra")).category
        let ankle = PainKind.other(name: try PainName("ankle")).category
        let expected = [
            PainKind.migraine.category, PainKind.headache.category, PainKind.jointPain(nil).category, PainKind.backPain.category, ankle, zebra
        ]

        let shuffled = [
            zebra, PainKind.backPain.category, ankle, PainKind.jointPain(.knees).category, PainKind.headache.category, PainKind.migraine.category
        ]

        let actual = shuffled.sorted()

        #expect(actual == expected)
    }

    @Test(arguments: [PainKind.migraine, .headache, .jointPain(.knees), .backPain, .other(name: try PainName("Sinus pain"))])
    func aCategoryDecodesAsItWasEncoded(kind: PainKind) throws {
        let expected = kind.category

        let actual = try JSONDecoder().decode(PainKind.Category.self, from: JSONEncoder().encode(kind.category))

        #expect(actual == expected)
        #expect(actual.kind == expected.kind)
    }

    @Test func aCategoryIsWrittenAsItsKindWithNoLocation() throws {
        let expected: String? = #"{"kind":"jointPain"}"#

        let actual = String(bytes: try JSONEncoder().encode(PainKind.jointPain(.knees).category), encoding: .utf8)

        #expect(actual == expected)
    }

    // Against a naive reference: two kinds are one category exactly when they are the same case and,
    // for named kinds, their names are equal once lowercased with every whitespace character dropped.
    // Names are drawn from a few letters in either case and spaces, so equal and unequal pairs both
    // come up often.
    @Test("Two kinds are one category exactly when the naive reference says so", .tags(.randomized))
    func twoKindsAreOneCategoryExactlyWhenTheReferenceSaysSo() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            func name() -> String {
                let characters: [Character] = ["a", "A", "b", "B", " ", "\t"]
                let drawn = (0 ..< generator.integer(in: 1 ... 5)).map { _ in characters[generator.integer(in: 0 ... characters.count - 1)] }
                return "x" + String(drawn)
            }
            func kind() -> PainKind {
                let locations: [JointLocation?] = [nil, .hands, .knees, .hips, .back, .other]
                switch generator.integer(in: 0 ... 4) {
                case 0: return .migraine
                case 1: return .headache
                case 2: return .jointPain(locations[generator.integer(in: 0 ... locations.count - 1)])
                case 3: return .backPain
                default: return (try? PainName(name())).map { .other(name: $0) } ?? .backPain
                }
            }
            func reference(_ kind: PainKind) -> String {
                switch kind {
                case .migraine: "migraine"
                case .headache: "headache"
                case .jointPain: "jointPain"
                case .backPain: "backPain"
                case .other(let name): "other:" + name.description.lowercased().filter { !$0.isWhitespace }
                }
            }
            let lhs = kind()
            let rhs = kind()
            let expected = reference(lhs) == reference(rhs)

            let actual = lhs.category == rhs.category

            #expect(actual == expected)
            #expect(!actual || lhs.category.hashValue == rhs.category.hashValue)
        }
    }
}
