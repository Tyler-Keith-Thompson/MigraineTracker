// Whether a writer's words may stand for the template: every number kept in its order beside its word,
// unit or month and none added, every month and unit as often, no cause, trigger or aura brought in,
// and not blank. Each test is self-contained.

import Testing
@testable import SummaryWriting

@Suite("SummaryDraft: accepting a writer's words")
struct SummaryDraftTests {
    // The template's numbers are 15 hours, 29.65 inHg, 18 °F and 2 migraines: words that keep all
    // four in that order, each beside its word or unit, stand however else they're worded.
    @Test func wordsKeepingEveryNumberStand() {
        let draft = SummaryDraft(
            facts: ["The pressure kept falling for about 15 hours, to about 29.65 inHg."],
            template: """
                Around both your migraines, the pressure kept falling for about 15 hours, to about 29.65 inHg. \
                The temperature dropped about 18 °F. 2 migraines are not a pattern.
                """
        )
        let words = """
            Both times, the pressure kept dropping for around 15 hours, down to about 29.65 inHg, and the \
            temperature fell about 18 °F. 2 migraines are not a pattern.
            """

        let actual = draft.accepts(words)

        #expect(actual)
    }

    // The same numbers in other roles or another order: 18 °F and 6 hours swapped, their units
    // traded, the 15 hours and the 6 hours traded between the pressure and the temperature, or the
    // sentences reordered. The words don't stand.
    @Test(arguments: [
        "The pressure kept falling for about 15 hours. The temperature dropped about 18 hours over 6 °F.",
        "The pressure kept falling for about 15 hours. The temperature dropped about 6 °F over 18 hours.",
        "The pressure kept falling for about 6 hours. The temperature dropped about 18 °F over 15 hours.",
        "The temperature dropped about 18 °F over 6 hours, and the pressure kept falling for about 15 hours."
    ])
    func wordsSwappingNumbersDontStand(words: String) {
        let draft = SummaryDraft(
            facts: [], template: "The pressure kept falling for about 15 hours. The temperature dropped about 18 °F over 6 hours."
        )

        let actual = draft.accepts(words)

        #expect(!actual)
    }

    // A date's month changed, or the same day written in another month: the words don't stand.
    @Test(arguments: [
        "On Nov 18 the temperature did the same, and no migraine came.",
        "On December 18 the temperature did the same, and no migraine came."
    ])
    func wordsChangingAMonthDontStand(words: String) {
        let draft = SummaryDraft(facts: [], template: "On Dec 18 the temperature did the same, and no migraine came.")

        let actual = draft.accepts(words)

        #expect(!actual)
    }

    // A month moved away from its day, though written as often: the words don't stand.
    @Test func aMonthAwayFromItsDayDoesntStand() {
        let draft = SummaryDraft(facts: [], template: "On Dec 18 the temperature did the same.")

        let actual = draft.accepts("That Dec, on the 18, the temperature did the same.")

        #expect(!actual)
    }

    // A unit changed beside its number, or a unit or a month written once more or once less than the
    // template writes it: the words don't stand.
    @Test(arguments: [
        "The pressure fell about 0.12 hPa over 12 hours, to about 29.65 inHg.",
        "The pressure fell about 0.12 inHg over 12 hours, to about 29.65 inHg, in inHg.",
        "The pressure fell about 0.12 inHg over 12 hours, to about 29.65 inHg, from Dec on.",
        "The pressure fell about 0.12 over 12 hours, to about 29.65 inHg."
    ])
    func wordsChangingAUnitOrItsCountDontStand(words: String) {
        let draft = SummaryDraft(facts: [], template: "The pressure fell about 0.12 inHg over 12 hours, to about 29.65 inHg.")

        let actual = draft.accepts(words)

        #expect(!actual)
    }

    // A number repeated: the count of numbers changes, so the words don't stand.
    @Test func wordsRepeatingANumberDontStand() {
        let draft = SummaryDraft(facts: [], template: "Around 2 of your 3 latest migraines, the humidity rose about 12 points.")

        let actual = draft.accepts("Around 2 of your 3 latest migraines, 2 times, the humidity rose about 12 points.")

        #expect(!actual)
    }

    // A number changed, dropped or added: the words don't stand.
    @Test(arguments: [
        "The pressure kept falling for about 16 hours, to about 29.65 inHg.",
        "The pressure kept falling for a while, to about 29.65 inHg.",
        "The pressure kept falling for about 15 hours, to about 29.65 inHg, 3 times."
    ])
    func wordsChangingANumberDontStand(words: String) {
        let draft = SummaryDraft(facts: [], template: "The pressure kept falling for about 15 hours, to about 29.65 inHg.")

        let actual = draft.accepts(words)

        #expect(!actual)
    }

    // A number keeps its separators: "1,013" and "1013" are different words of a number, and so are
    // "29.65" and "29,65".
    @Test(arguments: [("It fell to 1,013 hPa.", "It fell to 1013 hPa."), ("It fell to 29.65 inHg.", "It fell to 29,65 inHg.")])
    func aNumberIsReadWithItsSeparators(template: String, words: String) {
        let draft = SummaryDraft(facts: [], template: template)

        let actual = draft.accepts(words)

        #expect(!actual)
    }

    // A decimal is one number: its parts moved to other numbers don't stand for it.
    @Test func aDecimalsPartsDontStandForIt() {
        let draft = SummaryDraft(facts: [], template: "It fell to 29.65 inHg over 12 hours.")

        let actual = draft.accepts("It fell to 29 inHg over 12.65 hours.")

        #expect(!actual)
    }

    // A cause, a trigger or an aura the template doesn't name: the words don't stand, whatever their
    // case or the punctuation beside them. "Because" isn't "cause".
    @Test(arguments: [
        ("The falling pressure caused both migraines.", false),
        ("Falling pressure may be a Trigger for you.", false),
        ("Falling pressure may be your trigger.", false),
        ("An aura may come first.", false),
        ("Both came because the pressure fell.", true)
    ])
    func wordsBringingInAClaimDontStand(words: String, stands: Bool) {
        let draft = SummaryDraft(facts: [], template: "The pressure fell before both migraines.")

        let actual = draft.accepts(words)

        #expect(actual == stands)
    }

    // A claim word the template already holds may stay.
    @Test func aClaimWordTheTemplateHoldsStands() {
        let draft = SummaryDraft(facts: [], template: "You noted a trigger before it.")

        let actual = draft.accepts("Before it, you noted a trigger.")

        #expect(actual)
    }

    // Blank words never stand, even for a template with no numbers.
    @Test(arguments: ["", "   \n "])
    func blankWordsDontStand(words: String) {
        let draft = SummaryDraft(facts: [], template: "Nothing stood out.")

        let actual = draft.accepts(words)

        #expect(!actual)
    }
}
