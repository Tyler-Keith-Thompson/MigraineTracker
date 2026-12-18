import Foundation
import Generators
import MigraineLog
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing

struct TriggersTests {
    @Test func noTriggersAreGivenUnlessSaid() {
        let expected = Triggers([], other: nil)

        let actual = Triggers()

        #expect(actual == expected)
        #expect(actual.isEmpty)
    }

    @Test func anEntryHasNoTriggersUntilThePersonSays() {
        let expected = Triggers()

        let actual = MigraineEntry(start: Date(timeIntervalSince1970: 0)).triggers

        #expect(actual == expected)
    }

    @Test func aListedTriggerOrANamedOneIsNotEmpty() throws {
        let listed = Triggers([.stress])
        let named = Triggers(other: try TriggerName("Perfume"))

        #expect(!listed.isEmpty)
        #expect(!named.isEmpty)
    }

    @Test func togglingATriggerNotHeldPutsItIn() {
        let expected = Triggers([.stress, .alcohol])

        let actual = Triggers([.stress]).toggling(.alcohol)

        #expect(actual == expected)
    }

    @Test func togglingATriggerHeldTakesItOut() {
        let expected = Triggers([.alcohol])

        let actual = Triggers([.stress, .alcohol]).toggling(.stress)

        #expect(actual == expected)
    }

    @Test func togglingLeavesTheNamedTriggerAsItIs() throws {
        let name = try TriggerName("Perfume")
        let expected = Triggers([.period], other: name)

        let actual = Triggers(other: name).toggling(.period)

        #expect(actual == expected)
    }

    @Test func replacingAnEntrysTriggersKeepsEverythingElse() throws {
        let id = try #require(UUID(uuidString: "0F1E2D3C-4B5A-6978-8796-A5B4C3D2E1F0"))
        let start = Date(timeIntervalSince1970: 1_797_349_320)
        let end = Date(timeIntervalSince1970: 1_797_352_920)
        let triggers = Triggers([.caffeine], other: try TriggerName("Long drive"))
        let entry = MigraineEntry(id: id, start: start, end: end, severity: .moderate, kind: .jointPain(.knees))
        let expected = MigraineEntry(id: id, start: start, end: end, severity: .moderate, kind: .jointPain(.knees), triggers: triggers)

        let actual = entry.replacingTriggers(with: triggers)

        #expect(actual == expected)
    }

    @Test func theAppListsEightTriggersInTheOrderItOffersThem() {
        let expected: [Trigger] = [.poorSleep, .stress, .alcohol, .caffeine, .skippedMeal, .period, .brightLight, .strongSmell]

        let actual = Trigger.allCases

        #expect(actual == expected)
    }

    @Test(arguments: [
        (Trigger.poorSleep, ("poor sleep", "Poor sleep")),
        (.stress, ("stress", "Stress")),
        (.alcohol, ("alcohol", "Alcohol")),
        (.caffeine, ("caffeine", "Caffeine")),
        (.skippedMeal, ("skipped meal", "Skipped meal")),
        (.period, ("period", "Period")),
        (.brightLight, ("bright light or screens", "Bright light or screens")),
        (.strongSmell, ("strong smell", "Strong smell"))
    ] as [(Trigger, (String, String))])
    func eachTriggerHasANameAndATitle(trigger: Trigger, expected: (name: String, title: String)) {
        let actualName = trigger.name
        let actualTitle = trigger.title

        #expect(actualName == expected.name)
        #expect(actualTitle == expected.title)
    }

    @Test func noTriggersHaveNoNames() {
        let expected: [String] = []

        let actual = Triggers().names

        #expect(actual == expected)
    }

    // In the order the app lists them, whatever order they were picked in, then the person's own
    // as they wrote it.
    @Test func theNamesFollowTheListThenTheNamedTrigger() throws {
        let triggers = Triggers([.strongSmell, .stress, .poorSleep], other: try TriggerName("Perfume"))
        let expected = ["poor sleep", "stress", "strong smell", "Perfume"]

        let actual = triggers.names

        #expect(actual == expected)
    }

    @Test func everyTriggerNamedComesInTheListsOrder() throws {
        let triggers = Triggers(Set(Trigger.allCases), other: try TriggerName("Weather"))
        let expected = [
            "poor sleep", "stress", "alcohol", "caffeine", "skipped meal", "period", "bright light or screens", "strong smell", "Weather"
        ]

        let actual = triggers.names

        #expect(actual == expected)
    }

    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message.
    @Test("Toggling is a set's symmetric difference with the one trigger", .tags(.randomized))
    func togglingIsASymmetricDifference() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let common = Set(Trigger.allCases.filter { _ in generator.bernoulli(0.5) })
            let toggles = (0 ..< generator.integer(in: 0 ... 12)).map { _ in Trigger.allCases[generator.integer(in: 0 ... 7)] }
            // The reference: each toggle flips its trigger's membership by hand.
            var expected = common
            for trigger in toggles {
                expected = expected.symmetricDifference([trigger])
            }

            let actual = toggles.reduce(Triggers(common)) { $0.toggling($1) }.common

            #expect(actual == expected, "seed \(seed)")
        }
    }
}
