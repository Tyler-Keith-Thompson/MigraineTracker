import Foundation
@testable import RemoteLogging
import SharingRecord
import Testing

// A line Axiom took, read back as Settings shows it.
@Suite
struct SentLogLineTests {
    @Test func aLineReadsAsWhatItIsWithEachMemberInOrderAndWhatItMeans() {
        let json = Data(#"""
            {
                "_time": "2026-12-17T00:00:00.500Z",
                "appVersion": "1.0 (42)",
                "category": "DeviceSync",
                "deviceFamily": "iPhone",
                "level": "error",
                "message": "A pass failed",
                "osVersion": "iOS 26.2",
                "subsystem": "CloudSync"
            }
            """#.utf8)
        let item = SharedItem(destination: .axiom, kind: .logLine, sentAt: Date(), json: json)
        let expectedNames = ["level", "message", "subsystem", "category", "_time", "appVersion", "osVersion", "deviceFamily"]
        let expectedValues = ["error", "A pass failed", "CloudSync", "DeviceSync", "2026-12-17T00:00:00.500Z", "1.0 (42)", "iOS 26.2", "iPhone"]

        let actual = SentLogLine(item)

        #expect(actual.plainName == "An error Headfront logged")
        #expect(actual.fields.map(\.name) == expectedNames)
        #expect(actual.fields.map(\.value) == expectedValues)
        #expect(actual.fields.first?.meaning == "How serious it was: notice, error or fault.")
    }

    @Test(arguments: [("notice", "A notice Headfront logged"), ("fault", "A fault Headfront logged"), ("info", "A line Headfront logged")])
    func eachLevelReadsInItsOwnWords(level: String, expected: String) {
        let item = SharedItem(destination: .axiom, kind: .logLine, sentAt: Date(), json: Data(#"{"level":"\#(level)"}"#.utf8))

        let actual = SentLogLine(item).plainName

        #expect(actual == expected)
    }

    @Test func aMemberWithNoWordsComesLastAndSaysSo() {
        let item = SharedItem(destination: .axiom, kind: .logLine, sentAt: Date(), json: Data(#"{"zeta":1,"level":"error"}"#.utf8))
        let expected = [
            SharedField(name: "level", value: "error", meaning: "How serious it was: notice, error or fault."),
            SharedField(name: "zeta", value: "1", meaning: "Headfront has no words for this yet.")
        ]

        let actual = SentLogLine(item).fields

        #expect(actual == expected)
    }

    @Test func jsonThatIsntAnObjectReadsAsALineWithNoFields() {
        let item = SharedItem(destination: .axiom, kind: .logLine, sentAt: Date(), json: Data("nope".utf8))

        let actual = SentLogLine(item)

        #expect(actual.plainName == "A line Headfront logged")
        #expect(actual.fields.isEmpty)
    }

    // A member added to what is sent without its words fails here.
    @Test func everyMemberALineIsSentWithHasPlainWords() {
        let sent = Set(RemoteLogEntry.CodingKeys.allCases.map(\.stringValue))
        let explained = SentLogLine.memberMeanings.filter { !$0.meaning.isEmpty }.map(\.name)

        let actual = sent.subtracting(explained)

        #expect(actual.isEmpty)
        #expect(Set(explained) == sent)
    }
}
