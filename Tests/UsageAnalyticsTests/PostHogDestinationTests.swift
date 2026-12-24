import Afluent
import AfluentTesting
import Clocks
import DependencyInjection
import Events
import Foundation
import Instrumentation
import Logging
import Mockable
import RESTServiceURLSession
import Synchronization
import SwiftUITracking
import SharingRecord
import Testing
import URLMacro
@testable import UsageAnalytics

// The real destination, its HTTPDestination and the real RESTService client over a mocked transport,
// each test with a defaults suite of its own, named after it and unique to the run, removed when the
// test ends. Retries wait on a TestClock, advanced by a minute, the longest wait, once the
// destination sleeps.
@Suite(.timeLimit(.minutes(1)))
struct PostHogDestinationTests {
    @Test func aBatchIsPostedToTheHostsBatchEndpointAsJSONWithTheProjectTokenAndAnObjectForEachRecord() async throws {
        let suiteName = "PostHogDestinationTests.body.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let anonymousID = try #require(UUID(uuidString: "8B1E2D44-5F3A-4C6B-9D7E-0A1B2C3D4E5F"))
        defaults.set(try JSONEncoder().encode(AnonymousIDTimeline().starting(anonymousID, at: .distantPast)), forKey: AnonymousIDStore.key)
        try await withTestContainer {
            Container.sharingRecordStore.useProduction()
            let sent = Mutex<[(HTTPRequest, Data?)]>([])
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willProduce { request, body in
                sent.withLock { $0.append((request, body)) }
                return RESTServiceResponse(
                    data: Data("{\"status\":1}".utf8),
                    response: HTTPResponse(status: .ok),
                    url: #URL("https://us.i.posthog.com/batch/")
                )
            }
            Container.analyticsDefaults.register { defaults }
            Container.postHogTransport.register { transport }
            Container.analyticsClock.register { AnyClock(TestClock<Duration>()) }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            let sut = try PostHogDestination(projectToken: " phc_test\n", host: #URL("https://us.i.posthog.com"))
            let session = try #require(UUID(uuidString: "0193A5B2-7C00-7D3E-8F10-112233445566"))
            var context = ServiceContext.topLevel
            context[SessionKey.self] = session
            context[ApplicationKey.self] = ApplicationKey.Value(bundleIdentifier: "io.example.app", version: "1.4", build: "77")
            context[OperatingSystemKey.self] = OperatingSystemKey.Value(name: "iOS", version: "26.2.0")
            context[ScreenKey.self] = "Settings"
            let pickID = try #require(UUID(uuidString: "11111111-2222-4333-8444-555555555555"))
            let screenID = try #require(UUID(uuidString: "66666666-7777-4888-8999-AAAAAAAAAAAA"))
            let batch = [
                EventRecord(
                    id: pickID,
                    event: PressureUnitPicked(unit: .hectopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_465_600.125),
                    sourceLocation: nil,
                    context: context
                ),
                EventRecord(
                    id: screenID,
                    event: ScreenViewed(screen: "Home"),
                    timestamp: Date(timeIntervalSince1970: 1_797_465_601),
                    sourceLocation: nil,
                    context: context
                )
            ]
            let expectedURL = #URL("https://us.i.posthog.com/batch/")
            let expectedContentType = "application/json"
            let expectedBody: NSDictionary = [
                "api_key": "phc_test",
                "batch": [
                    [
                        "distinct_id": "8b1e2d44-5f3a-4c6b-9d7e-0a1b2c3d4e5f",
                        "event": "pressure_unit_picked",
                        "properties": [
                            "unit": "hectopascals",
                            "$screen_name": "Settings",
                            "$session_id": "0193a5b2-7c00-7d3e-8f10-112233445566",
                            "$app_version": "1.4",
                            "$os_name": "iOS",
                            "$os_version": "26.2.0",
                            "$lib": "headfront-traffluent",
                            "$process_person_profile": false,
                            "$geoip_disable": true
                        ],
                        "timestamp": "2026-12-17T00:00:00.125Z",
                        "uuid": "11111111-2222-4333-8444-555555555555"
                    ],
                    [
                        "distinct_id": "8b1e2d44-5f3a-4c6b-9d7e-0a1b2c3d4e5f",
                        "event": "$screen",
                        "properties": [
                            "$screen_name": "Home",
                            "$session_id": "0193a5b2-7c00-7d3e-8f10-112233445566",
                            "$app_version": "1.4",
                            "$os_name": "iOS",
                            "$os_version": "26.2.0",
                            "$lib": "headfront-traffluent",
                            "$process_person_profile": false,
                            "$geoip_disable": true
                        ],
                        "timestamp": "2026-12-17T00:00:01.000Z",
                        "uuid": "66666666-7777-4888-8999-aaaaaaaaaaaa"
                    ]
                ]
            ]

            try await sut.receive(batch).execute()

            let requests = sent.withLock { $0 }
            let request = try #require(requests.first)
            let body = try #require(request.1)
            let actualBody = try #require(try JSONSerialization.jsonObject(with: body) as? NSDictionary)
            #expect(requests.count == 1)
            #expect(request.0.method == .post)
            #expect(request.0.url == expectedURL)
            #expect(request.0.headerFields[.contentType] == expectedContentType)
            #expect(actualBody == expectedBody)
        }
    }

    // trackScreen(_:) stamps the screen's own name on its ScreenViewed as its ScreenKey too, so the
    // record here carries both, as the tab bar's screens' do.
    @Test(arguments: ScreenName.allCases)
    func everyScreenTheAppNamesGoesOutAsPostHogsScreenUnderItsName(screen: ScreenName) async throws {
        let suiteName = "PostHogDestinationTests.screen.\(screen.rawValue).\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let anonymousID = try #require(UUID(uuidString: "8B1E2D44-5F3A-4C6B-9D7E-0A1B2C3D4E5F"))
        defaults.set(try JSONEncoder().encode(AnonymousIDTimeline().starting(anonymousID, at: .distantPast)), forKey: AnonymousIDStore.key)
        try await withTestContainer {
            Container.sharingRecordStore.useProduction()
            let sent = Mutex<[Data?]>([])
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willProduce { _, body in
                sent.withLock { $0.append(body) }
                return RESTServiceResponse(
                    data: Data("{\"status\":1}".utf8),
                    response: HTTPResponse(status: .ok),
                    url: #URL("https://us.i.posthog.com/batch/")
                )
            }
            Container.analyticsDefaults.register { defaults }
            Container.postHogTransport.register { transport }
            Container.analyticsClock.register { AnyClock(TestClock<Duration>()) }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            let sut = try PostHogDestination(projectToken: "phc_test", host: #URL("https://us.i.posthog.com"))
            var context = ServiceContext.topLevel
            context[ScreenKey.self] = screen.rawValue
            let id = try #require(UUID(uuidString: "66666666-7777-4888-8999-AAAAAAAAAAAA"))
            let batch = [
                EventRecord(
                    id: id,
                    event: ScreenViewed(screen: screen.rawValue),
                    timestamp: Date(timeIntervalSince1970: 1_797_465_601),
                    sourceLocation: nil,
                    context: context
                )
            ]
            let expectedEvents: NSArray = [
                [
                    "distinct_id": "8b1e2d44-5f3a-4c6b-9d7e-0a1b2c3d4e5f",
                    "event": "$screen",
                    "properties": [
                        "$screen_name": screen.rawValue,
                        "$lib": "headfront-traffluent",
                        "$process_person_profile": false,
                        "$geoip_disable": true
                    ],
                    "timestamp": "2026-12-17T00:00:01.000Z",
                    "uuid": "66666666-7777-4888-8999-aaaaaaaaaaaa"
                ]
            ]

            try await sut.receive(batch).execute()

            let bodies = sent.withLock { $0 }
            let body = try #require(bodies.first ?? nil)
            let object = try #require(try JSONSerialization.jsonObject(with: body) as? NSDictionary)
            let actual = object["batch"] as? NSArray
            #expect(bodies.count == 1)
            #expect(actual == expectedEvents)
        }
    }

    @Test func aRecordWithoutSessionVersionsOrScreenStillGoesOutAnonymousWithThoseMembersLeftOut() async throws {
        let suiteName = "PostHogDestinationTests.bare.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let anonymousID = try #require(UUID(uuidString: "8B1E2D44-5F3A-4C6B-9D7E-0A1B2C3D4E5F"))
        defaults.set(try JSONEncoder().encode(AnonymousIDTimeline().starting(anonymousID, at: .distantPast)), forKey: AnonymousIDStore.key)
        try await withTestContainer {
            Container.sharingRecordStore.useProduction()
            let sent = Mutex<[Data]>([])
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willProduce { _, body in
                sent.withLock { $0.append(body ?? Data()) }
                return RESTServiceResponse(data: Data(), response: HTTPResponse(status: .ok), url: #URL("https://us.i.posthog.com/batch/"))
            }
            Container.analyticsDefaults.register { defaults }
            Container.postHogTransport.register { transport }
            Container.analyticsClock.register { AnyClock(TestClock<Duration>()) }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            let sut = try PostHogDestination(projectToken: "phc_test", host: #URL("https://us.i.posthog.com"))
            let batch = [EventRecord(event: QuietHoursPicked(), timestamp: Date(timeIntervalSince1970: 1_797_465_600), sourceLocation: nil)]
            let expectedProperties: NSDictionary = [
                "$lib": "headfront-traffluent",
                "$process_person_profile": false,
                "$geoip_disable": true
            ]

            try await sut.receive(batch).execute()

            let body = try #require(sent.withLock { $0.first })
            let object = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
            let event = try #require((object["batch"] as? [[String: Any]])?.first)
            let actualProperties = try #require(event["properties"] as? NSDictionary)
            let actualDistinctID = event["distinct_id"] as? String
            #expect(actualProperties == expectedProperties)
            #expect(actualDistinctID == "8b1e2d44-5f3a-4c6b-9d7e-0a1b2c3d4e5f")
        }
    }

    @Test func everyDestinationOverTheSameDefaultsSendsTheIdentifierKept() async throws {
        let suiteName = "PostHogDestinationTests.stable.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let anonymousID = try #require(UUID(uuidString: "8B1E2D44-5F3A-4C6B-9D7E-0A1B2C3D4E5F"))
        defaults.set(try JSONEncoder().encode(AnonymousIDTimeline().starting(anonymousID, at: .distantPast)), forKey: AnonymousIDStore.key)
        try await withTestContainer {
            Container.sharingRecordStore.useProduction()
            let sent = Mutex<[Data]>([])
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willProduce { _, body in
                sent.withLock { $0.append(body ?? Data()) }
                return RESTServiceResponse(data: Data(), response: HTTPResponse(status: .ok), url: #URL("https://us.i.posthog.com/batch/"))
            }
            Container.analyticsDefaults.register { defaults }
            Container.postHogTransport.register { transport }
            Container.analyticsClock.register { AnyClock(TestClock<Duration>()) }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            let earlier = try PostHogDestination(projectToken: "phc_test", host: #URL("https://us.i.posthog.com"))
            let later = try PostHogDestination(projectToken: "phc_test", host: #URL("https://us.i.posthog.com"))
            let batch = [EventRecord(event: SyncSwitched(enabled: true), timestamp: Date(timeIntervalSince1970: 1_797_465_600), sourceLocation: nil)]

            try await earlier.receive(batch).execute()
            try await earlier.receive(batch).execute()
            try await later.receive(batch).execute()

            func distinctID(of body: Data) throws -> String? {
                let object = try JSONSerialization.jsonObject(with: body) as? [String: Any]
                return (object?["batch"] as? [[String: Any]])?.first?["distinct_id"] as? String
            }
            let actual = try sent.withLock { $0 }.map(distinctID(of:))
            let expected = Array(repeating: Optional(anonymousID.uuidString.lowercased()), count: 3)
            #expect(actual == expected)
        }
    }

    @Test(arguments: [HTTPResponse.Status.badRequest, .unauthorized, .notFound, .contentTooLarge])
    func aBatchPostHogRefusesWithA4xxIsSentOnceAndDropped(status: HTTPResponse.Status) async throws {
        let suiteName = "PostHogDestinationTests.refused.\(status.code).\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let anonymousID = try #require(UUID(uuidString: "8B1E2D44-5F3A-4C6B-9D7E-0A1B2C3D4E5F"))
        defaults.set(try JSONEncoder().encode(AnonymousIDTimeline().starting(anonymousID, at: .distantPast)), forKey: AnonymousIDStore.key)
        try await withTestContainer {
            Container.sharingRecordStore.useProduction()
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willReturn(
                RESTServiceResponse(data: Data(), response: HTTPResponse(status: status), url: #URL("https://us.i.posthog.com/batch/"))
            )
            Container.analyticsDefaults.register { defaults }
            Container.postHogTransport.register { transport }
            Container.analyticsClock.register { AnyClock(TestClock<Duration>()) }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            let sut = try PostHogDestination(projectToken: "phc_test", host: #URL("https://us.i.posthog.com"))
            let batch = [EventRecord(event: SyncSwitched(enabled: true), timestamp: Date(timeIntervalSince1970: 1_797_465_600), sourceLocation: nil)]

            try await sut.receive(batch).execute()

            verify(transport).send(.any, body: .any).called(.once)
        }
    }

    // What fails for now: the batch is held, so the client's store keeps its records, until a later
    // attempt arrives, a minute of the clock at most after each failure.
    @Test(arguments: [
        TransientFailure.noNetwork, .timedOut, .connectionLost, .serverError, .unavailable, .tooManyRequests, .requestTimeout
    ])
    func aBatchThatFailsForNowIsHeldAndSentAgainUntilItArrives(failure: TransientFailure) async throws {
        let suiteName = "PostHogDestinationTests.transient.\(failure).\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let anonymousID = try #require(UUID(uuidString: "8B1E2D44-5F3A-4C6B-9D7E-0A1B2C3D4E5F"))
        defaults.set(try JSONEncoder().encode(AnonymousIDTimeline().starting(anonymousID, at: .distantPast)), forKey: AnonymousIDStore.key)
        try await withTestContainer {
            Container.sharingRecordStore.useProduction()
            let attempts = Mutex(0)
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willProduce { _, _ in
                let attempt = attempts.withLock { count in
                    count += 1
                    return count
                }
                return try failure.answer(attempt: attempt)
            }
            let clock = TestClock<Duration>()
            Container.analyticsDefaults.register { defaults }
            Container.postHogTransport.register { transport }
            Container.analyticsClock.register { AnyClock(clock) }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            let sut = try PostHogDestination(projectToken: "phc_test", host: #URL("https://us.i.posthog.com"))
            let batch = [EventRecord(event: SyncSwitched(enabled: true), timestamp: Date(timeIntervalSince1970: 1_797_465_600), sourceLocation: nil)]
            let returned = Mutex(false)

            let receiving = Task {
                try await sut.receive(batch).execute()
                returned.withLock { $0 = true }
            }
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(30))
            let returnedWhileWaiting = returned.withLock { $0 }
            await clock.advance(by: .seconds(60))
            try await receiving.value

            #expect(returnedWhileWaiting == false)
            verify(transport).send(.any, body: .any).called(2)
        }
    }

    @Test func aBatchTheClientCantSendIsSentOnceAndDropped() async throws {
        let suiteName = "PostHogDestinationTests.invalid.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let anonymousID = try #require(UUID(uuidString: "8B1E2D44-5F3A-4C6B-9D7E-0A1B2C3D4E5F"))
        defaults.set(try JSONEncoder().encode(AnonymousIDTimeline().starting(anonymousID, at: .distantPast)), forKey: AnonymousIDStore.key)
        try await withTestContainer {
            Container.sharingRecordStore.useProduction()
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willThrow(RESTServiceError.invalidRequest)
            Container.analyticsDefaults.register { defaults }
            Container.postHogTransport.register { transport }
            Container.analyticsClock.register { AnyClock(TestClock<Duration>()) }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            let sut = try PostHogDestination(projectToken: "phc_test", host: #URL("https://us.i.posthog.com"))
            let batch = [EventRecord(event: SyncSwitched(enabled: true), timestamp: Date(timeIntervalSince1970: 1_797_465_600), sourceLocation: nil)]

            try await sut.receive(batch).execute()

            verify(transport).send(.any, body: .any).called(.once)
        }
    }

    @Test func aBatchWithNoRecordsMakesNoRequest() async throws {
        let suiteName = "PostHogDestinationTests.empty.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let anonymousID = try #require(UUID(uuidString: "8B1E2D44-5F3A-4C6B-9D7E-0A1B2C3D4E5F"))
        defaults.set(try JSONEncoder().encode(AnonymousIDTimeline().starting(anonymousID, at: .distantPast)), forKey: AnonymousIDStore.key)
        try await withTestContainer {
            Container.sharingRecordStore.useProduction()
            let transport = MockRESTServiceTransport()
            Container.analyticsDefaults.register { defaults }
            Container.postHogTransport.register { transport }
            Container.analyticsClock.register { AnyClock(TestClock<Duration>()) }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            let sut = try PostHogDestination(projectToken: "phc_test", host: #URL("https://us.i.posthog.com"))

            try await sut.receive([]).execute()

            verify(transport).send(.any, body: .any).called(.never)
        }
    }

    @Test(arguments: [
        ("", PostHogSetupError.emptyProjectToken),
        (" \n\t", .emptyProjectToken),
        ("phx_personal", .personalAPIKey)
    ])
    func aTokenThatIsNoProjectTokenIsRefused(token: String, expected: PostHogSetupError) {
        withTestContainer {
            Container.sharingRecordStore.useProduction()
            Container.postHogTransport.register { MockRESTServiceTransport() }
            Container.analyticsClock.register { AnyClock(TestClock<Duration>()) }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }

            #expect(throws: expected) {
                try PostHogDestination(projectToken: token, host: #URL("https://us.i.posthog.com"))
            }
        }
    }

    @Test(arguments: [
        #URL("http://us.i.posthog.com"),
        #URL("https://user@us.i.posthog.com"),
        #URL("https://us.i.posthog.com?region=us"),
        #URL("https://us.i.posthog.com#batch"),
        #URL("https://us.i.posthog.com/batch"),
        #URL("https://us.i.posthog.com/batch/")
    ])
    func aHostThatIsNoPlainHTTPSInstanceIsRefused(host: URL) {
        withTestContainer {
            Container.sharingRecordStore.useProduction()
            Container.postHogTransport.register { MockRESTServiceTransport() }
            Container.analyticsClock.register { AnyClock(TestClock<Duration>()) }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }

            #expect(throws: PostHogSetupError.invalidHost) {
                try PostHogDestination(projectToken: "phc_test", host: host)
            }
        }
    }

    @Test func aSelfHostedInstanceUnderAPathIsPostedToTheBatchEndpointUnderIt() async throws {
        let suiteName = "PostHogDestinationTests.path.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let anonymousID = try #require(UUID(uuidString: "8B1E2D44-5F3A-4C6B-9D7E-0A1B2C3D4E5F"))
        defaults.set(try JSONEncoder().encode(AnonymousIDTimeline().starting(anonymousID, at: .distantPast)), forKey: AnonymousIDStore.key)
        try await withTestContainer {
            Container.sharingRecordStore.useProduction()
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willReturn(
                RESTServiceResponse(data: Data(), response: HTTPResponse(status: .ok), url: #URL("https://example.com/posthog/batch/"))
            )
            Container.analyticsDefaults.register { defaults }
            Container.postHogTransport.register { transport }
            Container.analyticsClock.register { AnyClock(TestClock<Duration>()) }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            let sut = try PostHogDestination(projectToken: "phc_test", host: #URL("https://example.com/posthog/"))
            let batch = [EventRecord(event: SyncSwitched(enabled: true), timestamp: Date(timeIntervalSince1970: 1_797_465_600), sourceLocation: nil)]
            let expected = #URL("https://example.com/posthog/batch/")

            try await sut.receive(batch).execute()

            verify(transport).send(.matching { $0.url == expected }, body: .any).called(.once)
        }
    }
}

/// A failure PostHog's destination sends a batch again after, then the 200 that ends it.
enum TransientFailure: String, CustomTestStringConvertible, Sendable {
    case noNetwork, timedOut, connectionLost, serverError, unavailable, tooManyRequests, requestTimeout

    var testDescription: String { rawValue }

    /// The transport's answer to attempt `attempt`, from 1: this failure first, then 200.
    func answer(attempt: Int) throws -> RESTServiceResponse {
        let url = #URL("https://us.i.posthog.com/batch/")
        guard attempt == 1 else {
            return RESTServiceResponse(data: Data(), response: HTTPResponse(status: .ok), url: url)
        }
        switch self {
        case .noNetwork: throw TransportFailure.notSent
        case .timedOut: throw TransportFailure.timedOut
        case .connectionLost: throw TransportFailure.connectionLost
        case .serverError: return RESTServiceResponse(data: Data(), response: HTTPResponse(status: .internalServerError), url: url)
        case .unavailable: return RESTServiceResponse(data: Data(), response: HTTPResponse(status: .serviceUnavailable), url: url)
        case .tooManyRequests: return RESTServiceResponse(data: Data(), response: HTTPResponse(status: .tooManyRequests), url: url)
        case .requestTimeout: return RESTServiceResponse(data: Data(), response: HTTPResponse(status: .requestTimeout), url: url)
        }
    }
}
