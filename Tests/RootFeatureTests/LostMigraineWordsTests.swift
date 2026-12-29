import Foundation
import MigraineLog
import Mockable
import Testing
@testable import MigraineLogging
@testable import RootFeature

// What the card's buttons are to VoiceOver, and its words while a try runs, for a change of an entry; its
// other words show in RootViewLostEditTests.
struct LostMigraineWordsTests {
    @Test(arguments: [
        (
            EntryEdit.start(Date(timeIntervalSince1970: 1_797_336_000)), "Saving…",
            "Try again to save the new time of your headache of Tuesday, December 15 at 3:42\u{202F}PM", "Leave its time as it was"
        ),
        (
            .kind(.migraine), "Changing…",
            "Try again to change your headache of Tuesday, December 15 at 3:42\u{202F}PM to a migraine", "Leave its kind as it was"
        ),
        (
            .triggers(Triggers([.stress])), "Saving…",
            "Try again to save what came before your headache of Tuesday, December 15 at 3:42\u{202F}PM", "Leave what came before it as it was"
        )
    ])
    func aChangesButtonsNameTheEntryAndWhatTheyDo(
        edit: EntryEdit, expectedUnderWay: String, expectedTryAgain: String, expectedDismissal: String
    ) throws {
        let clock = MockWallClock()
        given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
        let dates = LostMigraineDates(
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: try #require(TimeZone(identifier: "UTC")),
            clock: clock
        )
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320), kind: .headache)
        let failed = LostMigraine(entry: entry, change: .edit(edit), standing: .failed)
        let underWay = LostMigraine(entry: entry, change: .edit(edit), standing: .tryingAgain)
        let done = LostMigraine(entry: edit.applied(to: entry), change: .edit(edit), standing: .done)

        #expect(underWay.title == expectedUnderWay)
        #expect(failed.tryAgainLabel(dates) == expectedTryAgain)
        #expect(failed.dismissalLabel == expectedDismissal)
        #expect(done.dismissalLabel == "Close")
    }
}
