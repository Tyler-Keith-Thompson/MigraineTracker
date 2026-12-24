import Foundation
import SharingRecord
import Testing

// Reading an item's JSON back to show it.
@Suite
struct SentValueTests {
    @Test func eachKindOfValueReadsBackAsItWasSent() throws {
        let json = Data(#"{"s":"a/b","i":42,"d":1.5,"t":true,"f":false,"n":null,"a":[1,"x"],"o":{"k":"v","j":2}}"#.utf8)
        let expected: [String: String] = [
            "s": "a/b", "i": "42", "d": "1.5", "t": "true", "f": "false", "n": "null", "a": #"[1,"x"]"#, "o": #"{"j":2,"k":"v"}"#
        ]

        let object = try #require(SentValue.object(in: json))

        let actual = object.mapValues(\.text)
        #expect(actual == expected)
    }

    @Test func aValueThatIsntAnObjectIsNoObject() {
        let array = Data("[1,2]".utf8)
        let text = Data("not json".utf8)

        #expect(SentValue.object(in: array) == nil)
        #expect(SentValue.object(in: text) == nil)
    }

    @Test func aStringInsideAnObjectIsEscapedAsJSON() throws {
        let json = Data(#"{"o":{"q":"say \"hi\""}}"#.utf8)
        let expected = #"{"q":"say \"hi\""}"#

        let object = try #require(SentValue.object(in: json))

        #expect(object["o"]?.text == expected)
    }

    @Test func prettyJSONSortsTheKeysAndLeavesTextThatIsntJSONAsItIs() {
        let item = SharedItem(destination: .postHog, kind: .usageEvent, sentAt: Date(), json: Data(#"{"b":"x/y","a":1}"#.utf8))
        let text = SharedItem(destination: .axiom, kind: .logLine, sentAt: Date(), json: Data("plain".utf8))
        let expected = """
            {
              "a" : 1,
              "b" : "x/y"
            }
            """

        #expect(item.prettyJSON == expected)
        #expect(text.prettyJSON == "plain")
    }
}
