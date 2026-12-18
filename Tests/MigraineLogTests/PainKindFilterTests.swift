import Foundation
import Generators
import MigraineLog
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing

@Suite
struct PainKindFilterTests {
    @Test func allIncludesEveryKind() throws {
        let entries = [
            MigraineEntry(start: Date(timeIntervalSince1970: 0)),
            MigraineEntry(start: Date(timeIntervalSince1970: 1), kind: .headache),
            MigraineEntry(start: Date(timeIntervalSince1970: 2), kind: .jointPain(.hips)),
            MigraineEntry(start: Date(timeIntervalSince1970: 3), kind: .backPain),
            MigraineEntry(start: Date(timeIntervalSince1970: 4), kind: .other(name: try PainName("Sinus pain")))
        ]
        let expected = entries

        let actual = entries.filter(PainKindFilter.all.includes)

        #expect(actual == expected)
    }

    @Test func onlyACategoryIncludesItsEntriesWhereverTheJointAndHoweverTheNameIsSpelled() throws {
        let knees = MigraineEntry(start: Date(timeIntervalSince1970: 0), kind: .jointPain(.knees))
        let hands = MigraineEntry(start: Date(timeIntervalSince1970: 1), kind: .jointPain(.hands))
        let sinus = MigraineEntry(start: Date(timeIntervalSince1970: 2), kind: .other(name: try PainName("Sinus pain")))
        let shouted = MigraineEntry(start: Date(timeIntervalSince1970: 3), kind: .other(name: try PainName("SINUS  PAIN")))
        let entries = [MigraineEntry(start: Date(timeIntervalSince1970: 4)), knees, sinus, hands, shouted]
        let expectedJoints = [knees, hands]
        let expectedSinus = [sinus, shouted]

        let actualJoints = entries.filter(PainKindFilter.only(PainKind.jointPain(nil).category).includes)
        let actualSinus = entries.filter(PainKindFilter.only(shouted.kind.category).includes)

        #expect(actualJoints == expectedJoints)
        #expect(actualSinus == expectedSinus)
    }

    @Test func onlyMigrainesLeavesOutAKindNamedMigraine() throws {
        let named = MigraineEntry(start: Date(timeIntervalSince1970: 0), kind: .other(name: try PainName("Migraine")))
        let migraine = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let expected = [migraine]

        let actual = [named, migraine].filter(PainKindFilter.only(PainKind.migraine.category).includes)

        #expect(actual == expected)
    }

    @Test func aLogOfNoCategoryOffersNoChoice() {
        let expected: [PainKindFilter] = []

        let actual = PainKindFilter.choices(among: [])

        #expect(actual == expected)
    }

    @Test func aLogOfOneCategoryOffersNoChoice() {
        let expected: [PainKindFilter] = []

        let actual = PainKindFilter.choices(among: [PainKind.headache.category])

        #expect(actual == expected)
    }

    @Test func aLogOfTwoCategoriesOffersAllThenEach() {
        let expected: [PainKindFilter] = [.all, .only(PainKind.migraine.category), .only(PainKind.backPain.category)]

        let actual = PainKindFilter.choices(among: [PainKind.migraine.category, PainKind.backPain.category])

        #expect(actual == expected)
    }

    @Test func aLogOfEveryCategoryOffersAllThenEachInTheOrderGiven() throws {
        let sinus = PainKind.other(name: try PainName("Sinus pain")).category
        let categories = [
            PainKind.migraine.category, PainKind.headache.category, PainKind.jointPain(nil).category, PainKind.backPain.category, sinus
        ]
        let expected: [PainKindFilter] = [.all] + categories.map(PainKindFilter.only)

        let actual = PainKindFilter.choices(among: categories)

        #expect(actual == expected)
    }

    @Test func aPickOfACategoryTheLogHoldsStands() {
        let categories = [PainKind.migraine.category, PainKind.headache.category]
        let expected = PainKindFilter.only(PainKind.headache.category)

        let actual = PainKindFilter.only(PainKind.headache.category).resolved(among: categories)

        #expect(actual == expected)
    }

    @Test func aPickOfACategoryTheLogNoLongerHoldsIsAll() {
        let categories = [PainKind.migraine.category, PainKind.headache.category]
        let expected = PainKindFilter.all

        let actual = PainKindFilter.only(PainKind.backPain.category).resolved(among: categories)

        #expect(actual == expected)
    }

    // The log's last other kind deleted: the one left is all there is, and the filter's buttons go.
    @Test func aPickOverALogOfOneCategoryIsAll() {
        let expected = PainKindFilter.all

        let actual = PainKindFilter.only(PainKind.headache.category).resolved(among: [PainKind.headache.category])

        #expect(actual == expected)
    }

    @Test func allStaysAll() {
        let expected = PainKindFilter.all

        let actual = PainKindFilter.all.resolved(among: [PainKind.migraine.category, PainKind.headache.category])

        #expect(actual == expected)
    }

    @Test func noEntriesHoldNoCategory() {
        let expected: [PainKind.Category] = []

        let actual = PainKind.Category.present(in: [MigraineEntry]())

        #expect(actual == expected)
    }

    @Test func oneEntryHoldsItsCategory() {
        let expected = [PainKind.backPain.category]

        let actual = PainKind.Category.present(in: [MigraineEntry(start: Date(timeIntervalSince1970: 0), kind: .backPain)])

        #expect(actual == expected)
    }

    @Test func entriesHoldEachCategoryOnceInTheOrderCategoriesSort() throws {
        let entries = [
            MigraineEntry(start: Date(timeIntervalSince1970: 0), kind: .other(name: try PainName("Zebra"))),
            MigraineEntry(start: Date(timeIntervalSince1970: 1), kind: .jointPain(.knees)),
            MigraineEntry(start: Date(timeIntervalSince1970: 2)),
            MigraineEntry(start: Date(timeIntervalSince1970: 3), kind: .jointPain(.hands)),
            MigraineEntry(start: Date(timeIntervalSince1970: 4), kind: .other(name: try PainName("ankle"))),
            MigraineEntry(start: Date(timeIntervalSince1970: 5))
        ]
        let expected = [
            PainKind.migraine.category,
            PainKind.jointPain(nil).category,
            PainKind.other(name: try PainName("ankle")).category,
            PainKind.other(name: try PainName("Zebra")).category
        ]

        let actual = PainKind.Category.present(in: entries)

        #expect(actual == expected)
    }

    @Test func aCategoryIsNamedAsItsFirstEntrySpellsIt() throws {
        let entries = [
            MigraineEntry(start: Date(timeIntervalSince1970: 1), kind: .other(name: try PainName("Sinus Pain"))),
            MigraineEntry(start: Date(timeIntervalSince1970: 0), kind: .other(name: try PainName("sinus pain")))
        ]
        let expected = ["Sinus Pain"]

        let actual = PainKind.Category.present(in: entries).map(\.kind.name)

        #expect(actual == expected)
    }

    // Against a naive reference: the categories present are the sorted distinct categories of the
    // entries; the filter's choices are none below two and all plus each above; a pick resolves to
    // itself exactly when it is among those choices; and a filter keeps an entry exactly when it is
    // all or the entry's kind folds to the same reference as the pick's.
    @Test("Categories, choices, picks and filtering agree with the naive reference", .tags(.randomized))
    func categoriesChoicesPicksAndFilteringAgreeWithTheReference() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            func kind() -> PainKind {
                let names = ["Sinus pain", "sinus  PAIN", "Jaw", "jaw"]
                let locations: [JointLocation?] = [nil, .hands, .knees]
                switch generator.integer(in: 0 ... 4) {
                case 0: return .migraine
                case 1: return .headache
                case 2: return .jointPain(locations[generator.integer(in: 0 ... locations.count - 1)])
                case 3: return .backPain
                default: return (try? PainName(names[generator.integer(in: 0 ... names.count - 1)])).map { .other(name: $0) } ?? .backPain
                }
            }
            func reference(_ kind: PainKind) -> String {
                switch kind {
                case .migraine: "0"
                case .headache: "1"
                case .jointPain: "2"
                case .backPain: "3"
                case .other(let name): "4" + name.description.lowercased().filter { !$0.isWhitespace }
                }
            }
            let entries = (0 ..< generator.integer(in: 0 ... 6)).map { index in
                MigraineEntry(start: Date(timeIntervalSince1970: Double(index)), kind: kind())
            }
            let pick = kind()
            let filter = generator.bernoulli(0.25) ? PainKindFilter.all : .only(pick.category)
            let expectedReferences = Array(Set(entries.map { reference($0.kind) })).sorted()
            let expectedChoiceCount = expectedReferences.count > 1 ? expectedReferences.count + 1 : 0
            let picksAHeldKind = expectedReferences.count > 1 && expectedReferences.contains(reference(pick))
            let expectedResolved: PainKindFilter = if case .only = filter, picksAHeldKind {
                filter
            } else {
                .all
            }
            let expectedKept = entries.filter { entry in
                if case .only = filter { reference(entry.kind) == reference(pick) } else { true }
            }

            let present = PainKind.Category.present(in: entries)
            let actualReferences = present.map { reference($0.kind) }
            let actualChoiceCount = PainKindFilter.choices(among: present).count
            let actualResolved = filter.resolved(among: present)
            let actualKept = entries.filter(filter.includes)

            #expect(actualReferences == expectedReferences)
            #expect(actualChoiceCount == expectedChoiceCount)
            #expect(actualResolved == expectedResolved)
            #expect(actualKept == expectedKept)
        }
    }
}
