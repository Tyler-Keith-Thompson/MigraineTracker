import DependencyInjection
import Events
import Foundation
import Instrumentation
import Sessions
import SharingRecord
import SwiftUITracking
import Testing
import TrackingPlans
@testable import UsageAnalytics

// The tracking plan, read from every event type the app links (DiscoveredEvent.all): each event
// and each of its properties is listed here, so an event or property added later fails this test
// until someone reads it against the rule that none carries health data.
@Suite
struct TrackingPlanTests {
    @Test func everyEventAndPropertyIsUsageAloneAndNoneCarriesHealthData() {
        let expected: [String: [String: String]] = [
            "SessionEnded": ["duration": "Duration"],
            "SessionStarted": [:],
            "ScreenViewed": ["screen": "String"],
            "data_use_switched": ["enabled": "Bool", "source": "Source"],
            "onboarding_ended": ["outcome": "Outcome", "pageCount": "Int"],
            "pressure_unit_picked": ["unit": "Unit"],
            "quiet_hours_picked": [:],
            "sync_switched": ["enabled": "Bool"],
            "temperature_unit_picked": ["unit": "Unit"]
        ]

        let actual = Dictionary(uniqueKeysWithValues: DiscoveredEvent.all.map { event in
            (event.schema.name, Dictionary(uniqueKeysWithValues: event.schema.properties.map { ($0.name, $0.typeName) }))
        })

        #expect(actual == expected)
    }

    @Test func everyEventIsCollectedForAnalyticsAlone() {
        let expected: Set<ConsentCategory> = [.analytics]

        let actual = Set(DiscoveredEvent.all.map(\.schema.consentCategory))

        #expect(actual == expected)
    }

    @Test func theEnumeratedPropertiesHoldOnlyTheseValues() {
        let expectedOutcomes = ["finished", "skipped"]
        let expectedPressureUnits = ["inchesOfMercury", "hectopascals"]
        let expectedTemperatureUnits = ["fahrenheit", "celsius"]
        let expectedScreens = ["Home", "History", "Insights", "Settings", "Onboarding"]
        let expectedDataUseSources = ["calendar", "health", "medications"]

        let actualOutcomes = OnboardingEnded.Outcome.allCases.map(\.rawValue)
        let actualPressureUnits = PressureUnitPicked.Unit.allCases.map(\.rawValue)
        let actualTemperatureUnits = TemperatureUnitPicked.Unit.allCases.map(\.rawValue)
        let actualScreens = ScreenName.allCases.map(\.rawValue)
        let actualDataUseSources = DataUseSwitched.Source.allCases.map(\.rawValue)

        #expect(actualOutcomes == expectedOutcomes)
        #expect(actualPressureUnits == expectedPressureUnits)
        #expect(actualTemperatureUnits == expectedTemperatureUnits)
        #expect(actualScreens == expectedScreens)
        #expect(actualDataUseSources == expectedDataUseSources)
    }

    // Settings shows each event's plain name and each property's meaning beside what was sent, so an
    // event or property added without its words fails here.
    @Test func everyEventAndEachOfItsPropertiesHasPlainWords() {
        let events = DiscoveredEvent.all.map(\.schema)

        for schema in events {
            let explanation = EventExplanation.ofEvent(named: schema.name)
            #expect(explanation != nil, "\(schema.name) has no explanation")
            #expect(explanation?.plainName.isEmpty == false, "\(schema.name) has no plain name")
            for property in schema.properties {
                let meaning = explanation?.properties[property.name]
                #expect(meaning?.isEmpty == false, "\(schema.name).\(property.name) has no explanation")
            }
            let extra = Set(explanation?.properties.keys.map { $0 } ?? []).subtracting(schema.properties.map(\.name))
            #expect(extra.isEmpty, "\(schema.name) explains properties it doesn't have: \(extra.sorted())")
        }
    }

    // Every member the encoder writes, its own and those it adds to the event's properties, read
    // from a body written for a record carrying everything a record can.
    @Test func everyMemberThePostHogEncoderWritesHasPlainWords() throws {
        let suiteName = "TrackingPlanTests.members.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let plan = try TrackingPlan()
        var context = ServiceContext.topLevel
        context[SessionKey.self] = UUID()
        context[ApplicationKey.self] = ApplicationKey.Value(bundleIdentifier: "io.example.app", version: "1.4", build: "77")
        context[OperatingSystemKey.self] = OperatingSystemKey.Value(name: "iOS", version: "26.2.0")
        context[ScreenKey.self] = "Settings"
        let record = EventRecord(
            event: QuietHoursPicked(),
            timestamp: Date(timeIntervalSince1970: 1_797_465_600),
            sourceLocation: nil,
            context: context
        )
        var written: Data?
        withTestContainer {
            Container.analyticsDefaults.register { defaults }
            Container.sharingRecordStore.useProduction()
            let sut = PostHogBatchEncoder(
                projectToken: "phc_test",
                plan: plan,
                anonymousID: AnonymousID(),
                sharingRecord: Container.sharingRecordStore()
            )

            written = sut.requests(for: [record]).requests.first?.body.body
        }

        let body = try #require(written)

        let object = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        let event = try #require((object["batch"] as? [[String: Any]])?.first)
        let properties = try #require(event["properties"] as? [String: Any])
        let members = Set(event.keys).subtracting(["properties"]).union(properties.keys)
        let unexplained = members.filter { PostHogBatchEncoder.memberMeanings[$0]?.isEmpty != false }
        #expect(unexplained.isEmpty, "Members without words: \(unexplained.sorted())")
    }
}
