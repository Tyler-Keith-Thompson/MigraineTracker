import Foundation
import MigraineLog
import Testing

struct PainKindTests {
    @Test(arguments: [
        (PainKind.migraine, true),
        (.headache, true),
        (.jointPain(nil), false),
        (.jointPain(.knees), false),
        (.backPain, false),
        (.other(name: try PainName("Sinus pain")), false)
    ] as [(PainKind, Bool)])
    func onlyMigrainesAndHeadachesAreHeadaches(kind: PainKind, expected: Bool) {
        let actual = kind.isHeadache

        #expect(actual == expected)
    }

    @Test func thereAreFiveJointLocationsFromHandsToOther() {
        let expected: [JointLocation] = [.hands, .knees, .hips, .back, .other]

        let actual = JointLocation.allCases

        #expect(actual == expected)
    }

    @Test(arguments: [
        (PainKind.migraine, ["migraine", "Migraine", "I have a migraine"]),
        (.headache, ["headache", "Headache", "I have a headache"]),
        (.jointPain(nil), ["joint pain", "Joint pain", "I have joint pain"]),
        (.jointPain(.hands), ["joint pain in the hands", "Joint pain in the hands", "I have joint pain in my hands"]),
        (.jointPain(.knees), ["joint pain in the knees", "Joint pain in the knees", "I have joint pain in my knees"]),
        (.jointPain(.hips), ["joint pain in the hips", "Joint pain in the hips", "I have joint pain in my hips"]),
        (.jointPain(.back), ["joint pain in the back", "Joint pain in the back", "I have joint pain in my back"]),
        (.jointPain(.other), ["joint pain", "Joint pain", "I have joint pain"]),
        (.backPain, ["back pain", "Back pain", "I have back pain"]),
        (.other(name: try PainName("sinus pain")), ["sinus pain", "Sinus pain", "I have sinus pain"]),
        (.other(name: try PainName("Jaw ache")), ["Jaw ache", "Jaw ache", "I have Jaw ache"])
    ] as [(PainKind, [String])])
    // The name in a sentence, the title, then the first person.
    func eachKindIsNamedInASentenceAsATitleAndAsThePersonSaysIt(kind: PainKind, expected: [String]) {

        let actual = [kind.name, kind.title, kind.firstPerson]

        #expect(actual == expected)
    }

    @Test(arguments: [
        (PainKind.migraine, "a migraine"),
        (.headache, "a headache"),
        (.jointPain(nil), "joint pain"),
        (.jointPain(.knees), "joint pain in the knees"),
        (.backPain, "back pain"),
        (.other(name: try PainName("sinus pain")), "sinus pain")
    ] as [(PainKind, String)])
    func aKindTakesItsArticleAsTheObjectOfASentence(kind: PainKind, expected: String) {
        let actual = kind.nounPhrase

        #expect(actual == expected)
    }

    @Test(arguments: [
        ((PainKind.migraine, 1), "1 migraine"),
        ((.migraine, 3), "3 migraines"),
        ((.headache, 1), "1 headache"),
        ((.headache, 2), "2 headaches"),
        ((.jointPain(.knees), 1), "1 episode of joint pain in the knees"),
        ((.jointPain(nil), 2), "2 episodes of joint pain"),
        ((.backPain, 4), "4 episodes of back pain"),
        ((.other(name: try PainName("sinus pain")), 2), "2 episodes of sinus pain")
    ] as [((PainKind, Int), String)])
    func entriesOfAKindAreCounted(counted: (kind: PainKind, count: Int), expected: String) {
        let actual = counted.kind.counted(counted.count)

        #expect(actual == expected)
    }

    @Test(arguments: [
        (JointLocation.hands, "Hands"),
        (.knees, "Knees"),
        (.hips, "Hips"),
        (.back, "Back"),
        (.other, "Somewhere else")
    ])
    func eachJointLocationHasATitle(location: JointLocation, expected: String) {
        let actual = location.title

        #expect(actual == expected)
    }

    @Test(arguments: [
        ((PainKind.migraine, 1), "1 more migraine"),
        ((.migraine, 3), "3 more migraines"),
        ((.headache, 1), "1 more headache"),
        ((.headache, 5), "5 more headaches"),
        ((.jointPain(nil), 1), "1 more episode of joint pain"),
        ((.jointPain(.hips), 2), "2 more episodes of joint pain in the hips"),
        ((.backPain, 4), "4 more episodes of back pain"),
        ((.other(name: try PainName("Sinus pain")), 2), "2 more episodes of Sinus pain")
    ] as [((PainKind, Int), String)])
    func moreEntriesOfAKindAreCounted(counted: (kind: PainKind, count: Int), expected: String) {
        let actual = counted.kind.counted(more: counted.count)

        #expect(actual == expected)
    }

    @Test(arguments: [
        (PainKind.migraine, "migraines"),
        (.headache, "headaches"),
        (.jointPain(nil), "episodes of joint pain"),
        (.backPain, "episodes of back pain"),
        (.other(name: try PainName("Sinus pain")), "episodes of Sinus pain")
    ] as [(PainKind, String)])
    func eachKindsEntriesAreNamedUncounted(kind: PainKind, expected: String) {
        let actual = kind.plural

        #expect(actual == expected)
    }
}
