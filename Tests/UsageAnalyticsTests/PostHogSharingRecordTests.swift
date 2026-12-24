import Afluent
import AfluentTesting
import Clocks
import DependencyInjection
import Events
import Foundation
import Logging
import Mockable
import RESTServiceURLSession
import SharingRecord
import Synchronization
import SwiftUITracking
import Testing
import URLMacro
@testable import UsageAnalytics

// The real destination over a mocked transport, recording into a mocked sharing record whose
// record(_:) hands the test what it was given. Each test has a defaults suite of its own, named after
// it and unique to the run, removed when the test ends; retries wait on a TestClock.
@Suite(.timeLimit(.minutes(1)))
struct PostHogSharingRecordTests {
    @Test func eachEventPostHogTakesIsRecordedAsItWasSent() async throws {
        let suiteName = "PostHogSharingRecordTests.taken.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set("8B1E2D44-5F3A-4C6B-9D7E-0A1B2C3D4E5F", forKey: "usageAnalyticsAnonymousID")
        try await withTestContainer {
            let sent = Mutex<[Data]>([])
            let recorded = Mutex<[[SharedItem]]>([])
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willProduce { _, body in
                sent.withLock { $0.append(body ?? Data()) }
                return RESTServiceResponse(
                    data: Data("{\"status\":1}".utf8),
                    response: HTTPResponse(status: .ok),
                    url: #URL("https://us.i.posthog.com/batch/")
                )
            }
            let sharingRecord = MockSharingRecordStore()
            given(sharingRecord).record(.any).willProduce { items in
                recorded.withLock { $0.append(items) }
                return DeferredTask {}
            }
            Container.analyticsDefaults.register { defaults }
            Container.postHogTransport.register { transport }
            Container.analyticsClock.register { AnyClock(TestClock<Duration>()) }
            Container.sharingRecordStore.register { sharingRecord }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            let sut = try PostHogDestination(projectToken: "phc_test", host: #URL("https://us.i.posthog.com"))
            let batch = [
                EventRecord(
                    id: try #require(UUID(uuidString: "11111111-2222-4333-8444-555555555555")),
                    event: SyncSwitched(enabled: true),
                    timestamp: Date(timeIntervalSince1970: 1_797_465_600),
                    sourceLocation: nil,
                    context: .topLevel
                ),
                EventRecord(
                    id: try #require(UUID(uuidString: "66666666-7777-4888-8999-AAAAAAAAAAAA")),
                    event: ScreenViewed(screen: "Home"),
                    timestamp: Date(timeIntervalSince1970: 1_797_465_601),
                    sourceLocation: nil,
                    context: .topLevel
                )
            ]

            try await sut.receive(batch).execute()
            try await wait(until: recorded.withLock { !$0.isEmpty }, timeout: .seconds(30))

            let body = try #require(sent.withLock { $0.first })
            let sentEvents = try #require((try JSONSerialization.jsonObject(with: body) as? NSDictionary)?["batch"] as? [NSDictionary])
            let items = try #require(recorded.withLock { $0 }.first)
            let actualEvents = try items.map { try #require(try JSONSerialization.jsonObject(with: $0.json) as? NSDictionary) }
            #expect(recorded.withLock { $0.count } == 1)
            #expect(actualEvents == sentEvents)
            #expect(items.map(\.destination) == [.postHog, .postHog])
            #expect(items.map(\.kind) == [.usageEvent, .usageEvent])
        }
    }

    // A batch PostHog refused never reached it, so nothing is recorded as shared.
    @Test(arguments: [HTTPResponse.Status.badRequest, .unauthorized])
    func aBatchPostHogRefusesIsNotRecorded(status: HTTPResponse.Status) async throws {
        let suiteName = "PostHogSharingRecordTests.refused.\(status.code).\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        try await withTestContainer {
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willProduce { _, _ in
                RESTServiceResponse(data: Data(), response: HTTPResponse(status: status), url: #URL("https://us.i.posthog.com/batch/"))
            }
            let sharingRecord = MockSharingRecordStore()
            given(sharingRecord).record(.any).willProduce { _ in DeferredTask {} }
            Container.analyticsDefaults.register { defaults }
            Container.postHogTransport.register { transport }
            Container.analyticsClock.register { AnyClock(TestClock<Duration>()) }
            Container.sharingRecordStore.register { sharingRecord }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            let sut = try PostHogDestination(projectToken: "phc_test", host: #URL("https://us.i.posthog.com"))
            let batch = [
                EventRecord(event: QuietHoursPicked(), timestamp: Date(timeIntervalSince1970: 1_797_465_600), sourceLocation: nil, context: .topLevel)
            ]

            try await sut.receive(batch).execute()

            verify(sharingRecord).record(.any).called(.never)
        }
    }

    // Sent again after a 503, it is recorded once, as PostHog took it once.
    @Test func aBatchSentAgainIsRecordedOnceItIsTaken() async throws {
        let suiteName = "PostHogSharingRecordTests.retried.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        try await withTestContainer {
            let attempts = Mutex(0)
            let recorded = Mutex<[[SharedItem]]>([])
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willProduce { _, _ in
                let attempt = attempts.withLock { count in
                    count += 1
                    return count
                }
                let status: HTTPResponse.Status = attempt == 1 ? .serviceUnavailable : .ok
                return RESTServiceResponse(data: Data(), response: HTTPResponse(status: status), url: #URL("https://us.i.posthog.com/batch/"))
            }
            let sharingRecord = MockSharingRecordStore()
            given(sharingRecord).record(.any).willProduce { items in
                recorded.withLock { $0.append(items) }
                return DeferredTask {}
            }
            let clock = TestClock<Duration>()
            Container.analyticsDefaults.register { defaults }
            Container.postHogTransport.register { transport }
            Container.analyticsClock.register { AnyClock(clock) }
            Container.sharingRecordStore.register { sharingRecord }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            let sut = try PostHogDestination(projectToken: "phc_test", host: #URL("https://us.i.posthog.com"))
            let batch = [
                EventRecord(event: QuietHoursPicked(), timestamp: Date(timeIntervalSince1970: 1_797_465_600), sourceLocation: nil, context: .topLevel)
            ]

            let receiving = Task { try await sut.receive(batch).execute() }
            while attempts.withLock({ $0 }) < 2 {
                await clock.advance(by: .seconds(60))
                await Task.yield()
            }
            try await receiving.value
            try await wait(until: recorded.withLock { !$0.isEmpty }, timeout: .seconds(30))

            #expect(attempts.withLock { $0 } == 2)
            #expect(recorded.withLock { $0.map(\.count) } == [1])
        }
    }

    @Test func eachEventOfABatchBodyIsAnItemWithItsKeysSorted() throws {
        let sentAt = Date(timeIntervalSince1970: 1_797_465_600)
        let body = Data(#"""
            {
                "api_key": "phc_test",
                "batch": [
                    {
                        "uuid": "a",
                        "event": "sync_switched",
                        "properties": {
                            "enabled": true,
                            "$lib": "x/y"
                        }
                    },
                    {
                        "event": "$screen"
                    }
                ]
            }
            """#.utf8)
        let expected: [String?] = [#"{"event":"sync_switched","properties":{"$lib":"x/y","enabled":true},"uuid":"a"}"#, #"{"event":"$screen"}"#]

        let items = PostHogBatchEncoder.sharedItems(sentIn: body, at: sentAt)

        let actual = items.map { String(bytes: $0.json, encoding: .utf8) }
        #expect(actual == expected)
        #expect(items.map(\.sentAt) == [sentAt, sentAt])
    }

    @Test func aBodyThatIsntABatchIsNoItems() {
        let sentAt = Date(timeIntervalSince1970: 1_797_465_600)
        let noBatch = Data(#"{"api_key":"phc_test"}"#.utf8)
        let notJSON = Data("nope".utf8)
        let notObjects = Data(#"{"batch":[1,"x"]}"#.utf8)

        #expect(PostHogBatchEncoder.sharedItems(sentIn: noBatch, at: sentAt).isEmpty)
        #expect(PostHogBatchEncoder.sharedItems(sentIn: notJSON, at: sentAt).isEmpty)
        #expect(PostHogBatchEncoder.sharedItems(sentIn: notObjects, at: sentAt).isEmpty)
    }
}
