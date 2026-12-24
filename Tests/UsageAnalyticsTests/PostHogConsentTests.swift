import Afluent
import Clocks
import DependencyInjection
import Events
import Foundation
import Logging
import Mockable
import RESTServiceURLSession
import Synchronization
import SharingRecord
import Testing
import URLMacro
@testable import UsageAnalytics

// The real client delivering to the real PostHog destination over the real RESTService client and
// a mocked transport, as the app wires them: what reaches the network turns on the person's choice
// alone. Each test has a defaults suite of its own, named after it and unique to the run.
@Suite(.timeLimit(.minutes(1)))
struct PostHogConsentTests {
    @Test func withUsageAnalyticsOffNothingIsSentToPostHog() async throws {
        let suiteName = "PostHogConsentTests.off.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        try await withTestContainer {
            Container.sharingRecordStore.useProduction()
            let transport = MockRESTServiceTransport()
            Container.analyticsDefaults.register { defaults }
            Container.analyticsDestination.useProduction()
            Container.analyticsRecordStore.register { nil }
            Container.postHogTransport.register { transport }
            Container.analyticsClock.register { AnyClock(TestClock<Duration>()) }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            let postHog = try PostHogDestination(projectToken: "phc_test", host: #URL("https://us.i.posthog.com"))
            Container.analyticsServerDestination.register { postHog }
            Container.analyticsClient.useProduction()
            let sut = Container.analyticsClient()

            sut.tracker.track(SyncSwitched(enabled: true))
            sut.tracker.track(PressureUnitPicked(unit: .hectopascals))
            await sut.finish()

            verify(transport).send(.any, body: .any).called(.never)
            #expect(defaults.object(forKey: "usageAnalyticsAnonymousIDs") == nil)
        }
    }

    @Test func withUsageAnalyticsOnEachEventTrackedIsSentToPostHogInOrder() async throws {
        let suiteName = "PostHogConsentTests.on.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        try await withTestContainer {
            Container.sharingRecordStore.useProduction()
            let events = Mutex<[String]>([])
            let versions = Mutex<[[String?]]>([])
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willProduce { _, body in
                let object = try JSONSerialization.jsonObject(with: body ?? Data()) as? [String: Any]
                for event in object?["batch"] as? [[String: Any]] ?? [] {
                    let properties = event["properties"] as? [String: Any]
                    events.withLock { $0 += [event["event"] as? String ?? ""] }
                    versions.withLock {
                        $0 += [["$app_version", "$os_name", "$os_version"].map { properties?[$0] as? String }]
                    }
                }
                return RESTServiceResponse(data: Data(), response: HTTPResponse(status: .ok), url: #URL("https://us.i.posthog.com/batch/"))
            }
            Container.analyticsDefaults.register { defaults }
            Container.analyticsDestination.useProduction()
            Container.analyticsRecordStore.register { nil }
            Container.postHogTransport.register { transport }
            Container.analyticsClock.register { AnyClock(TestClock<Duration>()) }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            let postHog = try PostHogDestination(projectToken: "phc_test", host: #URL("https://us.i.posthog.com"))
            Container.analyticsServerDestination.register { postHog }
            Container.analyticsClient.useProduction()
            let sut = Container.analyticsClient()
            // The session started with the tracker, before the person opted in, so its start isn't
            // sent.
            let expected = ["temperature_unit_picked", "sync_switched"]
            // The running process's, as the client's enrichers read them: the test runner's bundle
            // and the Mac's system.
            let system = ProcessInfo.processInfo.operatingSystemVersion
            let expectedVersions = Array(repeating: [
                Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
                "macOS",
                "\(system.majorVersion).\(system.minorVersion).\(system.patchVersion)"
            ], count: 2)

            sut.tracker.track(PressureUnitPicked(unit: .hectopascals))
            sut.setGranted(true)
            sut.tracker.track(TemperatureUnitPicked(unit: .celsius))
            sut.tracker.track(SyncSwitched(enabled: false))
            await sut.finish()

            let actual = events.withLock { $0 }
            let actualVersions = versions.withLock { $0 }
            #expect(actual == expected)
            #expect(actualVersions == expectedVersions)
        }
    }

    // The session goes on through the opt-out, as Traffluent puts every event tracked in one, so the
    // event after opting in again goes without it.
    @Test func optingOutDrawsAnotherDistinctIDSoWhatIsSharedAfterOptingInAgainIsntLinkedToWhatCameBefore() async throws {
        let suiteName = "PostHogConsentTests.withdrawn.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(true, forKey: "usageAnalyticsGranted")
        try await withTestContainer {
            Container.sharingRecordStore.useProduction()
            let distinctIDs = Mutex<[String: String]>([:])
            let sessions = Mutex<[String: String?]>([:])
            let pickSent = SingleValueSubject<Void>()
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willProduce { _, body in
                let object = try JSONSerialization.jsonObject(with: body ?? Data()) as? [String: Any]
                for event in object?["batch"] as? [[String: Any]] ?? [] {
                    if let name = event["event"] as? String, let distinctID = event["distinct_id"] as? String {
                        distinctIDs.withLock { $0[name] = distinctID }
                        let session = (event["properties"] as? [String: Any])?["$session_id"] as? String
                        sessions.withLock { $0[name] = .some(session) }
                    }
                    if event["event"] as? String == "pressure_unit_picked" {
                        try? pickSent.send()
                    }
                }
                return RESTServiceResponse(data: Data(), response: HTTPResponse(status: .ok), url: #URL("https://us.i.posthog.com/batch/"))
            }
            Container.analyticsDefaults.register { defaults }
            Container.analyticsDestination.useProduction()
            Container.analyticsRecordStore.register { nil }
            Container.postHogTransport.register { transport }
            Container.analyticsClock.register { AnyClock(TestClock<Duration>()) }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            let postHog = try PostHogDestination(projectToken: "phc_test", host: #URL("https://us.i.posthog.com"))
            Container.analyticsServerDestination.register { postHog }
            Container.analyticsClient.useProduction()
            let sut = Container.analyticsClient()

            sut.tracker.track(PressureUnitPicked(unit: .hectopascals))
            try await pickSent.execute()
            let keptWhileOn = sut.anonymousID
            sut.setGranted(false)
            let keptOnceOff = sut.anonymousID
            sut.setGranted(true)
            sut.tracker.track(SyncSwitched(enabled: true))
            await sut.finish()

            let actual = distinctIDs.withLock { $0 }
            let actualSessions = sessions.withLock { $0 }
            let before = try #require(actual["pressure_unit_picked"])
            let after = try #require(actual["sync_switched"])
            #expect(keptWhileOn?.uuidString.lowercased() == before)
            #expect(keptOnceOff == nil)
            #expect(before != after)
            let sessionBefore = try #require(actualSessions["pressure_unit_picked"])
            let sessionAfter = try #require(actualSessions["sync_switched"])
            #expect(sessionBefore != nil)
            #expect(sessionAfter == nil)
        }
    }

    // The switch waits behind the session's start, which PostHog answers first with a 503, so it is
    // sent again once the clock moves; the pick, tracked meanwhile, is written into its request after
    // the new identifier starts: it still goes under the one it was tracked under, with its
    // session, and the event tracked after goes under the new one without that session.
    @Test func anEventTrackedBeforeANewAnonymousIDKeepsTheEarlierOneHoweverLateItIsSent() async throws {
        let suiteName = "PostHogConsentTests.newID.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(true, forKey: "usageAnalyticsGranted")
        try await withTestContainer {
            Container.sharingRecordStore.useProduction()
            let sent = Mutex<[SentEvent]>([])
            let firstSending = SingleValueSubject<Void>()
            let attempts = Mutex(0)
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willProduce { _, body in
                let object = try JSONSerialization.jsonObject(with: body ?? Data()) as? [String: Any]
                for event in object?["batch"] as? [[String: Any]] ?? [] {
                    let properties = event["properties"] as? [String: Any]
                    sent.withLock {
                        $0.append(SentEvent(
                            event: event["event"] as? String ?? "",
                            distinctID: event["distinct_id"] as? String,
                            session: properties?["$session_id"] as? String
                        ))
                    }
                }
                let attempt = attempts.withLock { count in
                    count += 1
                    return count
                }
                if attempt == 1 {
                    try? firstSending.send()
                }
                let status: HTTPResponse.Status = attempt == 1 ? .serviceUnavailable : .ok
                return RESTServiceResponse(data: Data(), response: HTTPResponse(status: status), url: #URL("https://us.i.posthog.com/batch/"))
            }
            Container.analyticsDefaults.register { defaults }
            Container.analyticsDestination.useProduction()
            Container.analyticsRecordStore.register { nil }
            Container.postHogTransport.register { transport }
            let clock = TestClock<Duration>()
            Container.analyticsClock.register { AnyClock(clock) }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            let postHog = try PostHogDestination(projectToken: "phc_test", host: #URL("https://us.i.posthog.com"))
            Container.analyticsServerDestination.register { postHog }
            Container.analyticsClient.useProduction()
            let sut = Container.analyticsClient()
            let earlier = try #require(sut.anonymousID).uuidString.lowercased()

            sut.tracker.track(SyncSwitched(enabled: true))
            try await firstSending.execute()
            sut.tracker.track(PressureUnitPicked(unit: .hectopascals))
            sut.startNewAnonymousID()
            let later = try #require(sut.anonymousID).uuidString.lowercased()
            sut.tracker.track(TemperatureUnitPicked(unit: .celsius))
            let tracked: Set = ["sync_switched", "pressure_unit_picked", "temperature_unit_picked"]
            while sent.withLock({ $0.filter { tracked.contains($0.event) }.count }) < 3 {
                await clock.advance(by: .seconds(60))
                await Task.yield()
            }
            await sut.finish()

            let actual = sent.withLock { $0 }.filter { tracked.contains($0.event) }
            let session = try #require(actual.first?.session)
            #expect(actual.map(\.event) == ["sync_switched", "pressure_unit_picked", "temperature_unit_picked"])
            #expect(actual.map(\.distinctID) == [earlier, earlier, later])
            #expect(actual.map(\.session) == [session, session, nil])
        }
    }
}

/// One event of a batch PostHog was sent, as the transport read it.
private struct SentEvent {
    let event: String
    let distinctID: String?
    let session: String?
}
