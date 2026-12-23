import Foundation
import MigraineLog
import RiskQuestionModule
import Testing

@Suite
struct NotificationIdentifierTests {
    private static let identifiers: [(PainKind, String)] = [
        (.migraine, "highMigraineRisk"),
        (.headache, "highHeadacheRisk"),
        (.jointPain(.knees), "highJointPainRisk"),
        (.jointPain(nil), "highJointPainRisk"),
        (.backPain, "highBackPainRisk")
    ]

    @Test(arguments: identifiers)
    func eachKindHasItsOwnIdentifier(kind: PainKind, expected: String) {
        let actual = kind.category.notificationIdentifier

        #expect(actual == expected)
    }

    // "Straße" and "STRASSE" are one kind once case-folded, though lowercasing keeps them apart.
    @Test func anotherKindIsNamedByItsFoldedName() throws {
        let kinds = [
            PainKind.other(name: try PainName("Straße pain")).category,
            PainKind.other(name: try PainName("STRASSE PAIN")).category
        ]
        let expected = ["highRisk:strassepain", "highRisk:strassepain"]

        let actual = kinds.map(\.notificationIdentifier)

        #expect(actual == expected)
    }
}
