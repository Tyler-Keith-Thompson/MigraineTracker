import Foundation
import MigraineLog
import Testing
@testable import PressureWidgetFeature

// The log widget's words, in US English in UTC. 1_797_435_840 is 2026-12-16 15:44 UTC.
@Suite
struct LogPainFaceTests {
    @Test(arguments: [
        (PainKind.migraine, "Log migraine"), (.headache, "Log headache"), (.backPain, "Log back pain"),
        (.jointPain(.knees), "Log joint pain in the knees"), (.other(name: try PainName("Sinus pain")), "Log Sinus pain")
    ])
    func theButtonNamesTheMainKind(kind: PainKind, expected: String) {
        let style = Date.FormatStyle(date: .omitted, time: .shortened, locale: Locale(identifier: "en_US"), timeZone: .gmt)

        let actual = LogPainFace.button(kind, wasUnsaved: false).title(style)

        #expect(actual == expected)
    }

    @Test func anEntryLoggedIsNamedWithItsTime() {
        let style = Date.FormatStyle(date: .omitted, time: .shortened, locale: Locale(identifier: "en_US"), timeZone: .gmt)
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_435_840), kind: .headache)
        let expected = "Headache logged at 3:44\u{202F}PM"

        let actual = LogPainFace.logged(entry).title(style)

        #expect(actual == expected)
    }

    @Test func withNoButtonTheWordsSayWhereToLog() {
        let actual = LogPainFace.unreadable.title(Date.FormatStyle(date: .omitted, time: .shortened))

        #expect(actual == "Open Headfront to log pain")
    }

    @Test func onlyAButtonWhoseLastTryFailedSaysSo() {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_435_840))
        let expected = "Wasn't saved. Try again."

        #expect(LogPainFace.button(.headache, wasUnsaved: true).note == expected)
        #expect(LogPainFace.button(.headache, wasUnsaved: false).note == nil)
        #expect(LogPainFace.logged(entry).note == nil)
        #expect(LogPainFace.unreadable.note == nil)
    }
}
