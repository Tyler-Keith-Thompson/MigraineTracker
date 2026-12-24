import Afluent
import AfluentTesting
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
            // The session the pick began ends as the person opts in, while sharing is still off, so
            // neither its start nor its end is sent, and the events after go in a new one.
            let expected = ["SessionStarted", "temperature_unit_picked", "sync_switched"]
            // The running process's, as the client's enrichers read them: the test runner's bundle
            // and the Mac's system.
            let system = ProcessInfo.processInfo.operatingSystemVersion
            let expectedVersions = Array(repeating: [
                Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
                "macOS",
                "\(system.majorVersion).\(system.minorVersion).\(system.patchVersion)"
            ], count: 3)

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

    // Opting in again ends the session the pick began, so the event after goes in a new one, and no
    // session is sent beside both identifiers.
    @Test func optingOutDrawsAnotherDistinctIDSoWhatIsSharedAfterOptingInAgainIsntLinkedToWhatCameBefore() async throws {
        let suiteName = "PostHogConsentTests.withdrawn.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(true, forKey: "usageAnalyticsGranted")
        try await withTestContainer {
            Container.sharingRecordStore.useProduction()
            let sent = Mutex<[SentEvent]>([])
            let pickSent = SingleValueSubject<Void>()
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

            let actual = sent.withLock { $0 }
            let pick = try #require(actual.first { $0.event == "pressure_unit_picked" })
            let switched = try #require(actual.first { $0.event == "sync_switched" })
            let identifiersOfEachSession = Dictionary(grouping: actual.filter { $0.session != nil }, by: \.session)
                .mapValues { Set($0.map(\.distinctID)) }
            #expect(keptWhileOn?.uuidString.lowercased() == pick.distinctID)
            #expect(keptOnceOff == nil)
            #expect(pick.distinctID != switched.distinctID)
            #expect(pick.session != nil)
            #expect(switched.session != nil)
            #expect(pick.session != switched.session)
            #expect(identifiersOfEachSession.values.allSatisfy { $0.count == 1 })
        }
    }

    // The switch waits behind the session's start, which PostHog answers first with a 503, so it is
    // sent again once the clock moves; the pick, tracked meanwhile, is written into its request after
    // the new identifier starts: it still goes under the one it was tracked under, with its
    // session, as does that session's end, and the event tracked after goes under the new one in a
    // session of its own.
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

            let every = sent.withLock { $0 }
            let actual = every.filter { tracked.contains($0.event) }
            let session = try #require(actual.first?.session)
            let laterSession = try #require(actual.last?.session)
            let identifiersOfEachSession = Dictionary(grouping: every.filter { $0.session != nil }, by: \.session)
                .mapValues { Set($0.map(\.distinctID)) }
            #expect(actual.map(\.event) == ["sync_switched", "pressure_unit_picked", "temperature_unit_picked"])
            #expect(actual.map(\.distinctID) == [earlier, earlier, later])
            #expect(actual.map(\.session) == [session, session, laterSession])
            #expect(session != laterSession)
            #expect(identifiersOfEachSession.values.allSatisfy { $0.count == 1 })
        }
    }

    // PostHog answers the pick's first request with a 503, so HTTPDestination waits before sending
    // it again; the person opts out meanwhile, and once the clock moves the pick is left out of the
    // next attempt, which, holding nothing else, isn't made.
    @Test func aBatchPostHogIsStillRetryingWhenThePersonOptsOutIsNeverSentAgain() async throws {
        let suiteName = "PostHogConsentTests.retrying.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(true, forKey: "usageAnalyticsGranted")
        try await withTestContainer {
            Container.sharingRecordStore.useProduction()
            let pickAttempts = Mutex(0)
            let pickRefused = SingleValueSubject<Void>()
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willProduce { _, body in
                let object = try JSONSerialization.jsonObject(with: body ?? Data()) as? [String: Any]
                let events = (object?["batch"] as? [[String: Any]] ?? []).compactMap { $0["event"] as? String }
                let isPick = events.contains("pressure_unit_picked")
                if isPick {
                    pickAttempts.withLock { $0 += 1 }
                    try? pickRefused.send()
                }
                let status: HTTPResponse.Status = isPick ? .serviceUnavailable : .ok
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
            let expectedAttempts = 1

            sut.tracker.track(PressureUnitPicked(unit: .hectopascals))
            try await pickRefused.execute()
            sut.setGranted(false)
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(30))
            await clock.advance(by: .seconds(60))
            await sut.finish()

            let actual = pickAttempts.withLock { $0 }
            #expect(actual == expectedAttempts)
        }
    }
}

/// One event of a batch PostHog was sent, as the transport read it.
private struct SentEvent {
    let event: String
    let distinctID: String?
    let session: String?
}
