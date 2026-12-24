import Afluent
import Clocks
import DependencyInjection
import Foundation
import Logging
import Mockable
import SharingRecord
@testable import PostHogFlags
import RESTServiceURLSession
import Synchronization
import Testing
import URLMacro
import UsageAnalytics

// The real vendor and RESTService client over a mocked transport: what one evaluation sends, and the
// tokens and hosts the vendor refuses to be made with.
@Suite(.timeLimit(.minutes(1)))
struct PostHogVendorRequestTests {
    @Test func anEvaluationPostsTheTokenTheAnonymousIDAndGeoIPOffAndNothingAboutThePerson() async throws {
        try await withTestContainer {
            let sentRequest = Mutex<HTTPRequest?>(nil)
            let sentBody = Mutex<Data?>(nil)
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willProduce { request, body in
                sentRequest.withLock { $0 = request }
                sentBody.withLock { $0 = body }
                return RESTServiceResponse(
                    data: Data(#"{"flags": {}}"#.utf8),
                    response: HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"]),
                    url: #URL("https://us.i.posthog.com/flags?v=2")
                )
            }
            Container.postHogFlagsTransport.register { transport }
            Container.postHogFlagsClock.register { AnyClock(TestClock<Duration>()) }
            Container.analyticsClient.register { MockAnalyticsClient() }
            Container.sharingRecordStore.useProduction()
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.RESTServiceClock.register { AnyClock(TestClock<Duration>()) }
            let anonymousID = try #require(UUID(uuidString: "6F1C2A9E-3B7D-4E10-9A55-0C3D2E1F4B6A"))
            let expectedBody: NSDictionary = [
                "api_key": "phc_test",
                "distinct_id": "6F1C2A9E-3B7D-4E10-9A55-0C3D2E1F4B6A",
                "geoip_disable": true
            ]
            let sut = try PostHogVendor(projectToken: " phc_test\n", host: #URL("https://us.i.posthog.com"))

            try await sut.refresh(for: anonymousID).execute()

            let request = try #require(sentRequest.withLock { $0 })
            let body = try #require(sentBody.withLock { $0 })
            let actualBody = try JSONSerialization.jsonObject(with: body) as? NSDictionary
            #expect(request.method == .post)
            #expect(request.scheme == "https")
            #expect(request.authority == "us.i.posthog.com")
            #expect(request.path == "/flags?v=2")
            #expect(request.headerFields[.contentType]?.hasPrefix("application/json") == true)
            #expect(request.headerFields[.acceptLanguage] == "en")
            #expect(request.headerFields[.authorization] == nil)
            #expect(actualBody == expectedBody)
        }
    }

    @Test func aHostWithAPathKeepsItBeforeTheFlagsEndpoint() async throws {
        try await withTestContainer {
            let sentPath = Mutex<String?>(nil)
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willProduce { request, _ in
                sentPath.withLock { $0 = request.path }
                return RESTServiceResponse(
                    data: Data(#"{"flags": {}}"#.utf8),
                    response: HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"]),
                    url: #URL("https://posthog.example.com/ingest/flags?v=2")
                )
            }
            Container.postHogFlagsTransport.register { transport }
            Container.postHogFlagsClock.register { AnyClock(TestClock<Duration>()) }
            Container.analyticsClient.register { MockAnalyticsClient() }
            Container.sharingRecordStore.useProduction()
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.RESTServiceClock.register { AnyClock(TestClock<Duration>()) }
            let expected = "/ingest/flags?v=2"
            let sut = try PostHogVendor(projectToken: "phc_test", host: #URL("https://posthog.example.com/ingest//"))

            try await sut.refresh(for: UUID()).execute()

            #expect(sentPath.withLock { $0 } == expected)
        }
    }

    @Test(arguments: [
        ("", PostHogFlagsSetupError.emptyProjectToken),
        (" \n\t", .emptyProjectToken),
        ("phx_personal", .personalAPIKey),
        (" phx_personal", .personalAPIKey)
    ])
    func aTokenThatIsntAProjectsIsRefused(token: String, expected: PostHogFlagsSetupError) {
        withTestContainer {
            Container.postHogFlagsTransport.register { MockRESTServiceTransport() }
            Container.postHogFlagsClock.register { AnyClock(TestClock<Duration>()) }
            Container.analyticsClient.register { MockAnalyticsClient() }
            Container.sharingRecordStore.useProduction()
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }

            #expect(throws: expected) {
                try PostHogVendor(projectToken: token, host: #URL("https://us.i.posthog.com"))
            }
        }
    }

    @Test(arguments: [
        #URL("http://us.i.posthog.com"),
        #URL("https://user@us.i.posthog.com"),
        #URL("https://user:secret@us.i.posthog.com"),
        #URL("https://us.i.posthog.com?v=2"),
        #URL("https://us.i.posthog.com#flags"),
        #URL("https://us.i.posthog.com/flags"),
        #URL("https://us.i.posthog.com/flags/"),
        #URL("file:///flags"),
        #URL("https:///nohost")
    ])
    func aHostThatIsntAPlainHTTPSInstanceIsRefused(host: URL) {
        withTestContainer {
            Container.postHogFlagsTransport.register { MockRESTServiceTransport() }
            Container.postHogFlagsClock.register { AnyClock(TestClock<Duration>()) }
            Container.analyticsClient.register { MockAnalyticsClient() }
            Container.sharingRecordStore.useProduction()
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            let expected = PostHogFlagsSetupError.invalidHost

            #expect(throws: expected) {
                try PostHogVendor(projectToken: "phc_test", host: host)
            }
        }
    }

    @Test func theVendorIsNamedAsItsCallerSaysAndPostHogOtherwise() throws {
        try withTestContainer {
            Container.postHogFlagsTransport.register { MockRESTServiceTransport() }
            Container.postHogFlagsClock.register { AnyClock(TestClock<Duration>()) }
            Container.analyticsClient.register { MockAnalyticsClient() }
            Container.sharingRecordStore.useProduction()
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            let expected = ["PostHog", "Remote"]

            let actual = [
                try PostHogVendor(projectToken: "phc_test", host: #URL("https://us.i.posthog.com")).name,
                try PostHogVendor(projectToken: "phc_test", host: #URL("https://us.i.posthog.com"), name: "Remote").name
            ]

            #expect(actual == expected)
        }
    }
}
