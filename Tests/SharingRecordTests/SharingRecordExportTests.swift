import Foundation
import SharingRecord
import Testing

// The exported document, read back as JSON. 1_798_000_000 is 2026-12-23T04:26:40Z.
@Suite
struct SharingRecordExportTests {
    @Test func theExportHoldsWhenItWasMadeAndEachItemAsItWasSent() throws {
        let exportedAt = Date(timeIntervalSince1970: 1_798_000_000)
        let event = SharedItem(
            destination: .postHog, kind: .usageEvent, sentAt: Date(timeIntervalSince1970: 1_797_999_000.25),
            json: Data(#"{"event":"sync_switched","properties":{"enabled":true}}"#.utf8)
        )
        let line = SharedItem(
            destination: .axiom, kind: .logLine, sentAt: Date(timeIntervalSince1970: 1_797_998_000),
            json: Data(#"{"level":"error","message":"A send failed"}"#.utf8)
        )
        let expected: NSDictionary = [
            "exported": "2026-12-23T04:26:40.000Z",
            "items": [
                [
                    "destination": "PostHog",
                    "kind": "usageEvent",
                    "sent": "2026-12-23T04:10:00.250Z",
                    "sentJSON": ["event": "sync_switched", "properties": ["enabled": true]]
                ],
                [
                    "destination": "Axiom",
                    "kind": "logLine",
                    "sent": "2026-12-23T03:53:20.000Z",
                    "sentJSON": ["level": "error", "message": "A send failed"]
                ]
            ]
        ]

        let json = SharingRecordExport.json(of: [event, line], exportedAt: exportedAt)

        let actual = try #require(try JSONSerialization.jsonObject(with: json) as? NSDictionary)
        #expect(actual == expected)
    }

    @Test func performanceDataGoesAsTheValuesSentNamingItsEncodingAndAFlagCheckAsItsJSON() throws {
        let exportedAt = Date(timeIntervalSince1970: 1_798_000_000)
        let traces = SharedItem(
            destination: .axiom, kind: .performanceData, sentAt: exportedAt,
            json: Data(#"{"scope":"Headfront","spans":[{"name":"Filling the weather"}]}"#.utf8)
        )
        let flags = SharedItem(
            destination: .postHog, kind: .flagCheck, sentAt: exportedAt,
            json: Data(#"{"api_key":"phc_test","distinct_id":"8B1E2D44","geoip_disable":true}"#.utf8)
        )
        let expected: [NSDictionary] = [
            [
                "destination": "Axiom",
                "kind": "performanceData",
                "sent": "2026-12-23T04:26:40.000Z",
                "sentAs": "OTLP protobuf",
                "sentValues": ["scope": "Headfront", "spans": [["name": "Filling the weather"]]]
            ],
            [
                "destination": "PostHog",
                "kind": "flagCheck",
                "sent": "2026-12-23T04:26:40.000Z",
                "sentJSON": ["api_key": "phc_test", "distinct_id": "8B1E2D44", "geoip_disable": true]
            ]
        ]

        let json = SharingRecordExport.json(of: [traces, flags], exportedAt: exportedAt)

        let document = try #require(try JSONSerialization.jsonObject(with: json) as? [String: Any])
        let actual = try #require(document["items"] as? [NSDictionary])
        #expect(actual == expected)
    }

    @Test func anEmptyRecordExportsNoItems() throws {
        let exportedAt = Date(timeIntervalSince1970: 1_798_000_000)
        let expected: NSDictionary = ["exported": "2026-12-23T04:26:40.000Z", "items": [Any]()]

        let json = SharingRecordExport.json(of: [], exportedAt: exportedAt)

        let actual = try #require(try JSONSerialization.jsonObject(with: json) as? NSDictionary)
        #expect(actual == expected)
    }

    @Test func anItemThatIsntAJSONObjectGoesAsText() throws {
        let exportedAt = Date(timeIntervalSince1970: 1_798_000_000)
        let item = SharedItem(destination: .axiom, kind: .logLine, sentAt: exportedAt, json: Data("not json".utf8))
        let expected: NSDictionary = [
            "destination": "Axiom", "kind": "logLine", "sent": "2026-12-23T04:26:40.000Z", "sentText": "not json"
        ]

        let json = SharingRecordExport.json(of: [item], exportedAt: exportedAt)

        let document = try #require(try JSONSerialization.jsonObject(with: json) as? [String: Any])
        let actual = try #require((document["items"] as? [NSDictionary])?.first)
        #expect(actual == expected)
    }

    @Test func theExportIsPrettyPrintedWithSortedKeysAndUnescapedSlashes() {
        let exportedAt = Date(timeIntervalSince1970: 1_798_000_000)
        let item = SharedItem(destination: .postHog, kind: .usageEvent, sentAt: exportedAt, json: Data(#"{"b":"x/y","a":1}"#.utf8))
        let expected = """
            {
              "exported" : "2026-12-23T04:26:40.000Z",
              "items" : [
                {
                  "destination" : "PostHog",
                  "kind" : "usageEvent",
                  "sent" : "2026-12-23T04:26:40.000Z",
                  "sentJSON" : {
                    "a" : 1,
                    "b" : "x/y"
                  }
                }
              ]
            }
            """

        let actual = String(bytes: SharingRecordExport.json(of: [item], exportedAt: exportedAt), encoding: .utf8)

        #expect(actual == expected)
    }
}
