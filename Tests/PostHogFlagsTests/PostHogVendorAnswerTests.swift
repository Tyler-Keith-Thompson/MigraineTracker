import Afluent
import Clocks
import DependencyInjection
import FeatureFlags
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

// The real vendor and RESTService client over a mocked transport answering as PostHog's
// `/flags?v=2` does: how each shape of flag and payload reads, through the vendor and through a
// FlagClient over it.
@Suite(.timeLimit(.minutes(1)))
struct PostHogVendorAnswerTests {
    @Test func aBooleanFlagAnswersWhetherItIsOnAndAMultivariateOneItsVariant() async throws {
        try await withTestContainer {
            let answer = """
            {
              "flags": {
                "new-checkout": {"key": "new-checkout", "enabled": true, "variant": null,
                                 "reason": {"code": "condition_match"}, "metadata": {"id": 1, "version": 3, "payload": null}},
                "dark-mode": {"key": "dark-mode", "enabled": false, "variant": null,
                              "reason": {"code": "no_condition_match"}, "metadata": {"id": 2, "version": 1, "payload": null}},
                "remote-log-level": {"key": "remote-log-level", "enabled": true, "variant": "info",
                                     "reason": {"code": "condition_match"}, "metadata": {"id": 3, "version": 2}}
              },
              "errorsWhileComputingFlags": false,
              "quotaLimited": [],
              "requestId": "0f8b5c3e-6d2a-4c1e-9b7f-3a2d1e0c9b8a"
            }
            """
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willReturn(
                RESTServiceResponse(
                    data: Data(answer.utf8),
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
            Container.RESTServiceClock.register { AnyClock(TestClock<Duration>()) }
            let sut = try PostHogVendor(projectToken: "phc_test", host: #URL("https://us.i.posthog.com"))
            let expected: [FlagValue?] = [.bool(true), .bool(false), .string("info")]

            try await sut.refresh(for: UUID()).execute()

            let actual = try ["new-checkout", "dark-mode", "remote-log-level"].map { key throws(VendorError) in
                try sut.resolve(key, in: EvaluationContext())
            }
            #expect(actual == expected)
            #expect(sut.status == .ready)
        }
    }

    @Test func aFlagClientReadsTheVendorsAnswersAsTheFlagsTypesAndAnUnknownFlagAsItsDefault() async throws {
        try await withTestContainer {
            let answer = """
            {"flags": {
              "new-checkout": {"key": "new-checkout", "enabled": true, "variant": null},
              "checkout-layout": {"key": "checkout-layout", "enabled": true, "variant": "stepped"}
            }}
            """
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willReturn(
                RESTServiceResponse(
                    data: Data(answer.utf8),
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
            Container.RESTServiceClock.register { AnyClock(TestClock<Duration>()) }
            let vendor = try PostHogVendor(projectToken: "phc_test", host: #URL("https://us.i.posthog.com"))
            let sut = FlagClient(vendor: vendor)
            let expectedCheckout = FlagEvaluation(value: true, reason: .resolved(by: "PostHog"))
            let expectedLayout = FlagEvaluation(value: "stepped", reason: .resolved(by: "PostHog"))
            let expectedUnknown = FlagEvaluation(value: false, reason: .default)
            let expectedMismatch = FlagEvaluation(value: 7, reason: .error(.typeMismatch))

            try await vendor.refresh(for: UUID()).execute()

            #expect(sut.evaluation(of: FeatureFlag("new-checkout", default: false)) == expectedCheckout)
            #expect(sut.evaluation(of: FeatureFlag("checkout-layout", default: "control")) == expectedLayout)
            #expect(sut.evaluation(of: FeatureFlag("not-in-posthog", default: false)) == expectedUnknown)
            #expect(sut.evaluation(of: FeatureFlag("checkout-layout", default: 7)) == expectedMismatch)
        }
    }

    @Test func aPayloadIsReadAsTheTypeAskedForWhicheverWayPostHogWritesIt() async throws {
        try await withTestContainer {
            let answer = #"""
            {"flags": {
              "spring-banner": {"key": "spring-banner", "enabled": true, "variant": null,
                                "metadata": {"payload": "{\"title\":\"Spring\",\"discount\":0.2,\"colors\":[\"red\",\"gold\"]}"}},
              "inline": {"key": "inline", "enabled": true, "variant": "b", "metadata": {"payload": {"title": "Inline", "discount": 1}}},
              "words": {"key": "words", "enabled": true, "variant": null, "metadata": {"payload": "not JSON"}},
              "quoted": {"key": "quoted", "enabled": true, "variant": null, "metadata": {"payload": "\"quoted\""}},
              "number": {"key": "number", "enabled": true, "variant": null, "metadata": {"payload": "30"}},
              "none": {"key": "none", "enabled": true, "variant": null, "metadata": {"payload": null}},
              "written-null": {"key": "written-null", "enabled": true, "variant": null, "metadata": {"payload": "null"}},
              "bare": {"key": "bare", "enabled": true, "variant": null}
            }}
            """#
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willReturn(
                RESTServiceResponse(
                    data: Data(answer.utf8),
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
            Container.RESTServiceClock.register { AnyClock(TestClock<Duration>()) }
            let sut = try PostHogVendor(projectToken: "phc_test", host: #URL("https://us.i.posthog.com"))
            let expectedBanner = Banner(title: "Spring", discount: 0.2, colors: ["red", "gold"])
            let expectedInline = Banner(title: "Inline", discount: 1, colors: nil)

            try await sut.refresh(for: UUID()).execute()

            #expect(try sut.payload(of: "spring-banner", as: Banner.self) == expectedBanner)
            #expect(try sut.payload(of: "inline", as: Banner.self) == expectedInline)
            #expect(try sut.payload(of: "words", as: String.self) == "not JSON")
            #expect(try sut.payload(of: "quoted", as: String.self) == "quoted")
            #expect(try sut.payload(of: "number", as: Int.self) == 30)
            #expect(try sut.payload(of: "none", as: FlagValue.self) == nil)
            #expect(try sut.payload(of: "written-null", as: FlagValue.self) == nil)
            #expect(try sut.payload(of: "bare", as: FlagValue.self) == nil)
            #expect(try sut.payload(of: "not-in-posthog", as: FlagValue.self) == nil)
            #expect(throws: TypeMismatch()) {
                try sut.payload(of: "spring-banner", as: Int.self)
            }
        }
    }

    @Test func noPayloadIsReadBeforeAnyEvaluation() throws {
        try withTestContainer {
            Container.postHogFlagsTransport.register { MockRESTServiceTransport() }
            Container.postHogFlagsClock.register { AnyClock(TestClock<Duration>()) }
            Container.analyticsClient.register { MockAnalyticsClient() }
            Container.sharingRecordStore.useProduction()
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            let sut = try PostHogVendor(projectToken: "phc_test", host: #URL("https://us.i.posthog.com"))

            let actual = try sut.payload(of: "spring-banner", as: FlagValue.self)

            #expect(actual == nil)
            #expect(sut.status == .notLoaded)
        }
    }

    @Test func aFlagPostHogFailedIsLeftOutAndAPartialAnswerKeepsWhatTheLastGaveForIt() async throws {
        try await withTestContainer {
            let answers = Mutex([
                #"{"flags": {"a": {"enabled": true}, "b": {"enabled": true}, "c": {"enabled": true}}}"#,
                #"{"flags": {"a": {"enabled": false}, "b": {"enabled": false, "failed": true}}, "errorsWhileComputingFlags": true}"#
            ])
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willProduce { _, _ in
                RESTServiceResponse(
                    data: Data(answers.withLock { $0.removeFirst() }.utf8),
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
            let sut = try PostHogVendor(projectToken: "phc_test", host: #URL("https://us.i.posthog.com"))
            let expected: [FlagValue?] = [.bool(false), .bool(true), .bool(true)]

            try await sut.refresh(for: UUID()).execute()
            try await sut.refresh(for: UUID()).execute()

            let actual = try ["a", "b", "c"].map { key throws(VendorError) in try sut.resolve(key, in: EvaluationContext()) }
            #expect(actual == expected)
        }
    }

    @Test func aCompleteAnswerDropsTheFlagsItNoLongerHoldsAndAFailedFlagReadsAsUnknown() async throws {
        try await withTestContainer {
            let answers = Mutex([
                #"{"flags": {"a": {"enabled": true}, "b": {"enabled": true}}}"#,
                #"{"flags": {"a": {"enabled": true, "failed": true}}, "errorsWhileComputingFlags": false}"#
            ])
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willProduce { _, _ in
                RESTServiceResponse(
                    data: Data(answers.withLock { $0.removeFirst() }.utf8),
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
            let sut = try PostHogVendor(projectToken: "phc_test", host: #URL("https://us.i.posthog.com"))
            let expected: [FlagValue?] = [nil, nil]

            try await sut.refresh(for: UUID()).execute()
            try await sut.refresh(for: UUID()).execute()

            let actual = try ["a", "b"].map { key throws(VendorError) in try sut.resolve(key, in: EvaluationContext()) }
            #expect(actual == expected)
        }
    }

    @Test func theFirstAnswerReportsEveryKeyItHoldsAndALaterOneOnlyThoseItChanged() async throws {
        try await withTestContainer {
            let answers = Mutex([
                #"{"flags": {"a": {"enabled": true}, "b": {"enabled": false}}}"#,
                #"{"flags": {"a": {"enabled": true}, "b": {"enabled": true}, "c": {"enabled": true, "variant": "x"}}}"#,
                #"{"flags": {"a": {"enabled": true}, "b": {"enabled": true}, "c": {"enabled": true, "variant": "x", "metadata": {"payload": "1"}}}}"#,
                #"{"flags": {"a": {"enabled": true}}}"#
            ])
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willProduce { _, _ in
                RESTServiceResponse(
                    data: Data(answers.withLock { $0.removeFirst() }.utf8),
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
            let sut = try PostHogVendor(projectToken: "phc_test", host: #URL("https://us.i.posthog.com"))
            // The first: both keys; the second: b changed and c added; the third: c's payload; the fourth:
            // b and c gone; forgetting: a.
            let expected = ["a", "b", "b", "c", "c", "b", "c", "a"]
            var changes = sut.changes.makeAsyncIterator()

            try await sut.refresh(for: UUID()).execute()
            try await sut.refresh(for: UUID()).execute()
            try await sut.refresh(for: UUID()).execute()
            try await sut.refresh(for: UUID()).execute()
            sut.forget()

            var actual: [String] = []
            while actual.count < expected.count, let key = try await changes.next() {
                actual.append(key)
            }
            #expect(actual == expected)
        }
    }

    @Test func aProjectOutOfFlagRequestsIsAFailureNotAnAnswerOfNoFlags() async throws {
        try await withTestContainer {
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willReturn(
                RESTServiceResponse(
                    data: Data(#"{"flags": {}, "errorsWhileComputingFlags": false, "quotaLimited": ["feature_flags"]}"#.utf8),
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
            Container.RESTServiceClock.register { AnyClock(TestClock<Duration>()) }
            let sut = try PostHogVendor(projectToken: "phc_test", host: #URL("https://us.i.posthog.com"))
            let expected = PostHogVendor.Failure.quotaLimited

            await #expect(throws: expected) {
                try await sut.refresh(for: UUID()).execute()
            }

            #expect(sut.status == .failed(expected))
        }
    }

    @Test func anotherProductsQuotaLeavesTheFlagsAnswered() async throws {
        try await withTestContainer {
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willReturn(
                RESTServiceResponse(
                    data: Data(#"{"flags": {"a": {"enabled": true}}, "quotaLimited": ["recordings"]}"#.utf8),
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
            Container.RESTServiceClock.register { AnyClock(TestClock<Duration>()) }
            let sut = try PostHogVendor(projectToken: "phc_test", host: #URL("https://us.i.posthog.com"))
            let expected = FlagValue.bool(true)

            try await sut.refresh(for: UUID()).execute()

            #expect(try sut.resolve("a", in: EvaluationContext()) == expected)
        }
    }
}

/// A payload of the shape the tests' flags carry.
private struct Banner: Codable, Equatable, FlagValueConvertible {
    let title: String
    let discount: Double
    let colors: [String]?
}
