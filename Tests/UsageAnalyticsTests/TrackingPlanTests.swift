import Events
import Sessions
import SwiftUITracking
import Testing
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
}
