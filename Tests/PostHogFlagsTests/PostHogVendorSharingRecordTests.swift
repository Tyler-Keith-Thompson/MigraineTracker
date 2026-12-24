import Afluent
import Clocks
import DependencyInjection
import Foundation
import Logging
import Mockable
@testable import PostHogFlags
import RESTServiceURLSession
import SharingRecord
import Synchronization
import Testing
import URLMacro
import UsageAnalytics

// The real vendor, RESTService client and record of what was shared (in memory) over a mocked
// transport: which evaluations the record keeps. A dropped connection is sent again after a backoff
// on RESTService's clock, an ImmediateClock here.
@Suite(.timeLimit(.minutes(1)))
struct PostHogVendorSharingRecordTests {
    @Test func aCheckPostHogAnsweredIsRecordedOnceAsTheBodySent() async throws {
        try await withTestContainer {
            let sentBodies = Mutex<[Data]>([])
            let attempts = Mutex(0)
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willProduce { _, body in
                sentBodies.withLock { $0.append(body ?? Data()) }
                // The first try is cut off, so the one answered is the second.
                let attempt = attempts.withLock { count in
                    count += 1
                    return count
                }
                guard attempt > 1 else { throw TransportFailure.connectionLost }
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
            Container.RESTServiceClock.register { AnyClock(ImmediateClock()) }
            let anonymousID = try #require(UUID(uuidString: "6F1C2A9E-3B7D-4E10-9A55-0C3D2E1F4B6A"))
            let record = Container.sharingRecordStore()
            let sut = try PostHogVendor(projectToken: "phc_test", host: #URL("https://us.i.posthog.com"))

            try await sut.refresh(for: anonymousID).execute()

            let actual = try await record.items().execute()
            let sent = sentBodies.withLock { $0 }
            #expect(sent.count == 2)
            #expect(actual.count == 1)
            #expect(actual.first?.destination == .postHog)
            #expect(actual.first?.kind == .flagCheck)
            #expect(actual.first?.json == sent.last)
        }
    }

    // A quota-limited answer is still PostHog's answer: the request reached it.
    @Test func aCheckAnsweredAsOverQuotaIsRecordedToo() async throws {
        try await withTestContainer {
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willReturn(
                RESTServiceResponse(
                    data: Data(#"{"flags": {}, "quotaLimited": ["feature_flags"]}"#.utf8),
                    response: HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"]),
                    url: #URL("https://us.i.posthog.com/flags?v=2")
                )
            )
            Container.postHogFlagsTransport.register { transport }
            Container.postHogFlagsClock.register { AnyClock(TestClock<Duration>()) }
            Container.analyticsClient.register { MockAnalyticsClient() }
            Container.sharingRecordStore.useProduction()
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.RESTServiceClock.register { AnyClock(ImmediateClock()) }
            let record = Container.sharingRecordStore()
            let sut = try PostHogVendor(projectToken: "phc_test", host: #URL("https://us.i.posthog.com"))

            await #expect(throws: PostHogVendor.Failure.quotaLimited) {
                try await sut.refresh(for: UUID()).execute()
            }

            let actual = try await record.items().execute()
            #expect(actual.map(\.kind) == [.flagCheck])
        }
    }

    @Test(arguments: [HTTPResponse.Status.unauthorized, .internalServerError])
    func aCheckPostHogRefusedIsNotRecorded(status: HTTPResponse.Status) async throws {
        try await withTestContainer {
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willReturn(
                RESTServiceResponse(
                    data: Data(#"{"type": "authentication_error"}"#.utf8),
                    response: HTTPResponse(status: status, headerFields: [.contentType: "application/json"]),
                    url: #URL("https://us.i.posthog.com/flags?v=2")
                )
            )
            Container.postHogFlagsTransport.register { transport }
            Container.postHogFlagsClock.register { AnyClock(TestClock<Duration>()) }
            Container.analyticsClient.register { MockAnalyticsClient() }
            Container.sharingRecordStore.useProduction()
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.RESTServiceClock.register { AnyClock(ImmediateClock()) }
            let record = Container.sharingRecordStore()
            let sut = try PostHogVendor(projectToken: "phc_test", host: #URL("https://us.i.posthog.com"))

            _ = try? await sut.refresh(for: UUID()).execute()

            let actual = try await record.items().execute()
            #expect(actual.isEmpty)
        }
    }

    @Test func aCheckThatWasNeverSentIsNotRecorded() async throws {
        try await withTestContainer {
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willThrow(TransportFailure.notSent)
            Container.postHogFlagsTransport.register { transport }
            Container.postHogFlagsClock.register { AnyClock(TestClock<Duration>()) }
            Container.analyticsClient.register { MockAnalyticsClient() }
            Container.sharingRecordStore.useProduction()
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.RESTServiceClock.register { AnyClock(ImmediateClock()) }
            let record = Container.sharingRecordStore()
            let sut = try PostHogVendor(projectToken: "phc_test", host: #URL("https://us.i.posthog.com"))

            _ = try? await sut.refresh(for: UUID()).execute()

            let actual = try await record.items().execute()
            verify(transport).send(.any, body: .any).called(.exactly(2))
            #expect(actual.isEmpty)
        }
    }
}

// What Settings shows of a check the record kept.
@Suite
struct SentFlagCheckTests {
    @Test func everyMemberACheckSendsHasItsWordsAndNoWordsNameAMemberItDoesnt() {
        let sent = Set(FlagsRequest.CodingKeys.allCases.map(\.rawValue))
        let explained = Set(SentFlagCheck.memberMeanings.map(\.name))

        #expect(sent == explained)
        #expect(SentFlagCheck.memberMeanings.count == explained.count)
    }

    @Test func aCheckListsEachMemberSentWithItsValueAndMeaning() throws {
        let json = try JSONEncoder().encode(FlagsRequest(apiKey: "phc_test", distinctID: "6F1C2A9E-3B7D-4E10-9A55-0C3D2E1F4B6A"))
        let item = SharedItem(destination: .postHog, kind: .flagCheck, sentAt: Date(), json: json)
        let expectedNames = ["distinct_id", "api_key", "geoip_disable"]
        let expectedValues = ["6F1C2A9E-3B7D-4E10-9A55-0C3D2E1F4B6A", "phc_test", "true"]

        let actual = SentFlagCheck(item)

        #expect(actual.plainName == "Checked which features are on")
        #expect(actual.fields.map(\.name) == expectedNames)
        #expect(actual.fields.map(\.value) == expectedValues)
        #expect(actual.fields.allSatisfy { $0.meaning != "Headfront has no words for this yet." })
    }

    @Test func aMemberWithoutWordsSaysSoAndAnItemThatIsntAnObjectHasNoFields() {
        let later = SharedItem(destination: .postHog, kind: .flagCheck, sentAt: Date(), json: Data(#"{"later":1}"#.utf8))
        let notAnObject = SharedItem(destination: .postHog, kind: .flagCheck, sentAt: Date(), json: Data("[]".utf8))
        let expected = [SharedField(name: "later", value: "1", meaning: "Headfront has no words for this yet.")]

        let actual = SentFlagCheck(later).fields

        #expect(actual == expected)
        #expect(SentFlagCheck(notAnObject).fields.isEmpty)
    }
}
