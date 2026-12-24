// Property tests: any batch of the app's events encodes to the body a naive reference builds. Each
// test is self-contained; see PostHogDestinationTests.swift for hand-worked cases.

import DependencyInjection
import Events
import Foundation
import Generators
import Instrumentation
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import SwiftUITracking
import SharingRecord
import Testing
import TrackingPlans
@testable import UsageAnalytics

@Suite("UsageAnalytics: PostHog's body", .timeLimit(.minutes(1)))
struct PostHogBatchEncoderPropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds`
    // for `Gen<UInt64>.always(<seed>)`. Draws are append-only: a new field draws last.
    // Timestamps fall on eighths of a second, which a Double holds exactly, so the reference's
    // milliseconds are the encoder's whatever its rounding.
    @Test("Any batch of the app's events encodes to the body a naive reference builds", .tags(.randomized))
    func anyBatchMatchesTheReference() async throws {
        let suiteName = "PostHogBatchEncoderPropertyTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let plan = try TrackingPlan()
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await withTestContainer {
            Container.analyticsDefaults.register { defaults }
            Container.sharingRecordStore.useProduction()
            let sut = PostHogBatchEncoder(
                projectToken: "phc_property",
                plan: plan,
                anonymousID: AnonymousID(),
                sharingRecord: Container.sharingRecordStore()
            )
            await propertyCheck(count: 200, input: seeds) { seed in
                var generator = Xoshiro256StarStar(seed: seed)
                let records = (0 ..< generator.integer(in: 0 ... 12)).map { _ in
                    ReferenceRecord.draw(using: &generator)
                }

                let requests = sut.requests(for: records.map(\.record))

                let distinctID = defaults.string(forKey: "usageAnalyticsAnonymousID")?.lowercased()
                let expected: NSDictionary? = records.isEmpty ? nil : [
                    "api_key": "phc_property",
                    "batch": records.map { $0.expected(distinctID: distinctID ?? "") }
                ]
                let actual = try? requests.requests.first.flatMap {
                    try JSONSerialization.jsonObject(with: $0.body.body) as? NSDictionary
                }
                #expect(requests.requests.count == (records.isEmpty ? 0 : 1), "seed \(seed)")
                #expect(requests.skippedRecords.isEmpty, "seed \(seed)")
                #expect(actual == expected, "seed \(seed)")
            }
        }
    }
}

/// A record of one of the app's events, drawn at random, beside the JSON object PostHog's body
/// should hold for it, worked out the obvious way: a dictionary written member by member.
private struct ReferenceRecord {
    let record: EventRecord
    let event: String
    let properties: [String: Any]
    let timestamp: String

    static func draw(using generator: inout Xoshiro256StarStar) -> ReferenceRecord {
        let drawn = DrawnEvent.draw(using: &generator)
        let event = drawn.event
        let name = drawn.name
        var properties = drawn.properties
        var context = ServiceContext.topLevel
        if generator.bernoulli(0.5) {
            let last = UInt8(generator.integer(in: 0 ... 255))
            let session = UUID(uuid: (0x01, 0x93, 0xA5, 0xB2, 0x7C, 0x00, 0x7D, 0x3E, 0x8F, 0x10, 0x11, 0x22, 0x33, 0x44, 0x55, last))
            context[SessionKey.self] = session
            properties["$session_id"] = session.uuidString.lowercased()
        }
        if generator.bernoulli(0.5) {
            let version = "1.\(generator.integer(in: 0 ... 9))"
            context[ApplicationKey.self] = ApplicationKey.Value(bundleIdentifier: "io.example", version: version, build: "1")
            properties["$app_version"] = version
        }
        if generator.bernoulli(0.5) {
            let version = "26.\(generator.integer(in: 0 ... 4)).0"
            context[OperatingSystemKey.self] = OperatingSystemKey.Value(name: "iOS", version: version)
            properties["$os_name"] = "iOS"
            properties["$os_version"] = version
        }
        if generator.bernoulli(0.5) {
            let screen = ScreenName.allCases[generator.integer(in: 0 ... 4)].rawValue
            context[ScreenKey.self] = screen
            if name != "$screen" {
                properties["$screen_name"] = screen
            }
        }
        properties["$lib"] = "headfront-traffluent"
        properties["$process_person_profile"] = false
        properties["$geoip_disable"] = true
        // Eighths of a second from 2001 through 2099.
        let eighths = generator.integer(in: 7_890_048_000 ... 32_503_679_999)
        let timestamp = Date(timeIntervalSince1970: Double(eighths) / 8)
        let record = EventRecord(event: event, timestamp: timestamp, sourceLocation: nil, context: context)
        return ReferenceRecord(record: record, event: name, properties: properties, timestamp: Self.iso8601(timestamp))
    }

    /// One of the app's events, its name in PostHog and the properties it carries there.
    private struct DrawnEvent {
        let event: any Event
        let name: String
        let properties: [String: Any]

        static func draw(using generator: inout Xoshiro256StarStar) -> DrawnEvent {
            let event: any Event
            var properties: [String: Any] = [:]
            let name: String
            switch generator.integer(in: 0 ... 6) {
            case 0:
                let enabled = generator.bernoulli(0.5)
                event = SyncSwitched(enabled: enabled)
                name = "sync_switched"
                properties["enabled"] = enabled
            case 1:
                let unit = PressureUnitPicked.Unit.allCases[generator.integer(in: 0 ... 1)]
                event = PressureUnitPicked(unit: unit)
                name = "pressure_unit_picked"
                properties["unit"] = unit.rawValue
            case 2:
                let unit = TemperatureUnitPicked.Unit.allCases[generator.integer(in: 0 ... 1)]
                event = TemperatureUnitPicked(unit: unit)
                name = "temperature_unit_picked"
                properties["unit"] = unit.rawValue
            case 3:
                let outcome = OnboardingEnded.Outcome.allCases[generator.integer(in: 0 ... 1)]
                // Not drawn, so the draws after it stay as they were for every seed.
                let pageCount = 12
                event = OnboardingEnded(outcome: outcome, pageCount: pageCount)
                name = "onboarding_ended"
                properties["outcome"] = outcome.rawValue
                properties["pageCount"] = pageCount
            case 4:
                event = QuietHoursPicked()
                name = "quiet_hours_picked"
            case 5:
                let source = DataUseSwitched.Source.allCases[generator.integer(in: 0 ... 2)]
                let enabled = generator.bernoulli(0.5)
                event = DataUseSwitched(source: source, enabled: enabled)
                name = "data_use_switched"
                properties["source"] = source.rawValue
                properties["enabled"] = enabled
            default:
                let screen = ScreenName.allCases[generator.integer(in: 0 ... 4)].rawValue
                event = ScreenViewed(screen: screen)
                name = "$screen"
                properties["$screen_name"] = screen
            }
            return DrawnEvent(event: event, name: name, properties: properties)
        }
    }

    /// The object PostHog's body holds for the record, sent under `distinctID`.
    func expected(distinctID: String) -> NSDictionary {
        [
            "distinct_id": distinctID,
            "event": event,
            "properties": properties,
            "timestamp": timestamp,
            "uuid": record.id.uuidString.lowercased()
        ]
    }

    /// The time as ISO 8601 in UTC with milliseconds, through Foundation's formatter.
    private static func iso8601(_ date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true, timeZone: .gmt))
    }
}
