import Foundation
import SharingRecord
import Testing
import UsageAnalytics

// An event PostHog took, read back as Settings shows it.
@Suite
struct SentUsageEventTests {
    @Test func anEventReadsAsWhatThePersonDidWithEachMemberAndWhatItMeans() {
        let json = Data(#"""
            {
                "distinct_id": "8b1e2d44",
                "event": "pressure_unit_picked",
                "properties": {
                    "$lib": "headfront-traffluent",
                    "$screen_name": "Settings",
                    "unit": "hectopascals"
                },
                "timestamp": "2026-12-17T00:00:00.125Z",
                "uuid": "1111"
            }
            """#.utf8)
        let item = SharedItem(destination: .postHog, kind: .usageEvent, sentAt: Date(), json: json)
        let expectedName = "Picked the pressure unit"
        let expected = [
            SharedField(name: "event", value: "pressure_unit_picked", meaning: "The event's name, as PostHog keeps it."),
            SharedField(
                name: "distinct_id",
                value: "8b1e2d44",
                meaning: "Your anonymous ID: drawn at random on this device, never your name or the device's. "
                    + "Starting a new one, or turning sharing off, replaces it."
            ),
            SharedField(name: "timestamp", value: "2026-12-17T00:00:00.125Z", meaning: "When it happened, in UTC."),
            SharedField(name: "uuid", value: "1111", meaning: "Identifies this event, so PostHog keeps it once if it's sent again."),
            SharedField(name: "unit", value: "hectopascals", meaning: "The unit you picked: inches of mercury or hectopascals."),
            SharedField(name: "$lib", value: "headfront-traffluent", meaning: "The code that sent it."),
            SharedField(name: "$screen_name", value: "Settings", meaning: "The screen it happened on.")
        ]

        let actual = SentUsageEvent(item)

        #expect(actual.plainName == expectedName)
        #expect(actual.fields == expected)
    }

    // A screen view goes as PostHog's own $screen.
    @Test func aScreenViewReadsAsOpeningAScreen() {
        let item = SharedItem(destination: .postHog, kind: .usageEvent, sentAt: Date(), json: Data(#"{"event":"$screen"}"#.utf8))

        let actual = SentUsageEvent(item).plainName

        #expect(actual == "Opened a screen")
    }

    @Test func anEventWithNoWordsReadsAsItsNameAndSaysSo() {
        let item = SharedItem(
            destination: .postHog, kind: .usageEvent, sentAt: Date(), json: Data(#"{"event":"mystery","properties":{"what":1,"$who":2}}"#.utf8)
        )
        let expected = [
            SharedField(name: "event", value: "mystery", meaning: "The event's name, as PostHog keeps it."),
            SharedField(name: "what", value: "1", meaning: "Headfront has no words for this yet."),
            SharedField(name: "$who", value: "2", meaning: "Headfront has no words for this yet.")
        ]

        let actual = SentUsageEvent(item)

        #expect(actual.plainName == "mystery")
        #expect(actual.fields == expected)
    }

    @Test func jsonThatIsntAnEventReadsAsAUsageEventWithNoFields() {
        let notJSON = SharedItem(destination: .postHog, kind: .usageEvent, sentAt: Date(), json: Data("nope".utf8))
        let noName = SharedItem(destination: .postHog, kind: .usageEvent, sentAt: Date(), json: Data(#"{"event":3}"#.utf8))

        let actual = [SentUsageEvent(notJSON), SentUsageEvent(noName)]

        #expect(actual.map(\.plainName) == ["A usage event", "A usage event"])
        #expect(actual.map(\.fields) == [[], []])
    }
}
