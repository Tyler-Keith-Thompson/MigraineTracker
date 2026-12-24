import Afluent
import AfluentTesting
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

// The real vendor and RESTService client over a mocked transport that fails as PostHog or the
// network can: what each failure reads as, every flag's default while nothing was ever fetched, and
// the last answer kept once one was. A dropped connection is sent again after a backoff on
// RESTService's clock, an ImmediateClock here.
@Suite(.timeLimit(.minutes(1)))
struct PostHogVendorFailureTests {
    @Test func beforeAnyEvaluationEveryFlagReadsItsDefaultAsNotReady() throws {
        try withTestContainer {
            Container.postHogFlagsTransport.register { MockRESTServiceTransport() }
            Container.postHogFlagsClock.register { AnyClock(TestClock<Duration>()) }
            Container.analyticsClient.register { MockAnalyticsClient() }
            Container.sharingRecordStore.useProduction()
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            let vendor = try PostHogVendor(projectToken: "phc_test", host: #URL("https://us.i.posthog.com"))
            let sut = FlagClient(vendor: vendor)
            let expected = FlagEvaluation(value: false, reason: .error(.vendorNotReady))

            let actual = sut.evaluation(of: FeatureFlag("new-checkout", default: false))

            #expect(actual == expected)
            #expect(vendor.status == .notLoaded)
        }
    }

    @Test(arguments: [
        (HTTPResponse.Status.unauthorized, PostHogVendor.Failure.unauthorized),
        (.forbidden, .unauthorized),
        (.tooManyRequests, .rateLimited),
        (.badRequest, .unexpectedStatus),
        (.notFound, .unexpectedStatus),
        (.internalServerError, .serverError),
        (.serviceUnavailable, .serverError),
        (.gatewayTimeout, .serverError)
    ])
    func aRefusedEvaluationFailsWithWhyAndEveryFlagReadsItsDefault(status: HTTPResponse.Status, expected: PostHogVendor.Failure) async throws {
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
            let vendor = try PostHogVendor(projectToken: "phc_test", host: #URL("https://us.i.posthog.com"))
            let sut = FlagClient(vendor: vendor)
            let expectedEvaluation = FlagEvaluation(value: false, reason: .error(.vendorFailure))

            await #expect(throws: expected) {
                try await vendor.refresh(for: UUID()).execute()
            }

            #expect(vendor.status == .failed(expected))
            #expect(sut.evaluation(of: FeatureFlag("new-checkout", default: false)) == expectedEvaluation)
            verify(transport).send(.any, body: .any).called(.once)
        }
    }

    // A request that may have reached PostHog is sent again too: asking for the flags changes
    // nothing there, though the method is POST.
    @Test(arguments: [TransportFailure.notSent, .timedOut, .connectionLost])
    func offlineTheEvaluationIsSentOnceMoreThenFailsAsUnreachable(failure: TransportFailure) async throws {
        try await withTestContainer {
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willThrow(failure)
            Container.postHogFlagsTransport.register { transport }
            Container.postHogFlagsClock.register { AnyClock(TestClock<Duration>()) }
            Container.analyticsClient.register { MockAnalyticsClient() }
            Container.sharingRecordStore.useProduction()
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.RESTServiceClock.register { AnyClock(ImmediateClock()) }
            let vendor = try PostHogVendor(projectToken: "phc_test", host: #URL("https://us.i.posthog.com"))
            let sut = FlagClient(vendor: vendor)
            let expected = PostHogVendor.Failure.unreachable
            let expectedEvaluation = FlagEvaluation(value: "notice", reason: .error(.vendorFailure))

            await #expect(throws: expected) {
                try await vendor.refresh(for: UUID()).execute()
            }

            #expect(vendor.status == .failed(expected))
            #expect(sut.evaluation(of: FeatureFlag("remote-log-level", default: "notice")) == expectedEvaluation)
            verify(transport).send(.any, body: .any).called(.exactly(2))
        }
    }

    @Test(arguments: [
        ("not JSON", "application/json"),
        (#"{"featureFlags": {"a": true}}"#, "application/json"),
        (#"{"flags": {"a": {"variant": "b"}}}"#, "application/json"),
        (#"{"flags": {"a": {"enabled": true}}}"#, "text/html"),
        ("", "application/json")
    ])
    func anAnswerThatIsntPostHogsFlagsFailsAsMalformed(body: String, contentType: String) async throws {
        try await withTestContainer {
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willReturn(
                RESTServiceResponse(
                    data: Data(body.utf8),
                    response: HTTPResponse(status: .ok, headerFields: [.contentType: contentType]),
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
            let sut = try PostHogVendor(projectToken: "phc_test", host: #URL("https://us.i.posthog.com"))
            let expected = PostHogVendor.Failure.malformedResponse

            await #expect(throws: expected) {
                try await sut.refresh(for: UUID()).execute()
            }

            #expect(sut.status == .failed(expected))
        }
    }

    @Test func afterAnAnswerAFailureKeepsItAndTheNextAnswerReplacesIt() async throws {
        try await withTestContainer {
            let answers = Mutex<[Result<RESTServiceResponse, TransportFailure>]>([
                .success(RESTServiceResponse(
                    data: Data(#"{"flags": {"remote-log-level": {"enabled": true, "variant": "info"}}}"#.utf8),
                    response: HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"]),
                    url: #URL("https://us.i.posthog.com/flags?v=2")
                )),
                .failure(.notSent),
                .failure(.notSent),
                .success(RESTServiceResponse(
                    data: Data(#"{"flags": {"remote-log-level": {"enabled": true, "variant": "debug"}}}"#.utf8),
                    response: HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"]),
                    url: #URL("https://us.i.posthog.com/flags?v=2")
                ))
            ])
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willProduce { _, _ in
                try answers.withLock { $0.removeFirst() }.get()
            }
            Container.postHogFlagsTransport.register { transport }
            Container.postHogFlagsClock.register { AnyClock(TestClock<Duration>()) }
            Container.analyticsClient.register { MockAnalyticsClient() }
            Container.sharingRecordStore.useProduction()
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.RESTServiceClock.register { AnyClock(ImmediateClock()) }
            let vendor = try PostHogVendor(projectToken: "phc_test", host: #URL("https://us.i.posthog.com"))
            let sut = FlagClient(vendor: vendor)
            let flag = FeatureFlag("remote-log-level", default: "notice")
            let expectedStale = FlagEvaluation(value: "info", reason: .resolved(by: "PostHog"))
            let expectedFresh = FlagEvaluation(value: "debug", reason: .resolved(by: "PostHog"))

            try await vendor.refresh(for: UUID()).execute()
            await #expect(throws: PostHogVendor.Failure.unreachable) {
                try await vendor.refresh(for: UUID()).execute()
            }
            let actualStale = sut.evaluation(of: flag)
            let actualStaleStatus = vendor.status
            try await vendor.refresh(for: UUID()).execute()

            #expect(actualStale == expectedStale)
            #expect(actualStaleStatus == .stale(.unreachable))
            #expect(sut.evaluation(of: flag) == expectedFresh)
            #expect(vendor.status == .ready)
        }
    }

    @Test func aFailureAfterAFailureStaysFailedAndAnAnswerAfterOneIsReady() async throws {
        try await withTestContainer {
            let answers = Mutex<[HTTPResponse.Status]>([.internalServerError, .tooManyRequests, .ok])
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willProduce { _, _ in
                RESTServiceResponse(
                    data: Data(#"{"flags": {"a": {"enabled": true}}}"#.utf8),
                    response: HTTPResponse(status: answers.withLock { $0.removeFirst() }, headerFields: [.contentType: "application/json"]),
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
            let sut = try PostHogVendor(projectToken: "phc_test", host: #URL("https://us.i.posthog.com"))
            var actual: [PostHogVendor.Status] = []
            let expected: [PostHogVendor.Status] = [.failed(.serverError), .failed(.rateLimited), .ready]

            _ = try? await sut.refresh(for: UUID()).execute()
            actual.append(sut.status)
            _ = try? await sut.refresh(for: UUID()).execute()
            actual.append(sut.status)
            try await sut.refresh(for: UUID()).execute()
            actual.append(sut.status)

            #expect(actual == expected)
            #expect(throws: Never.self) { try sut.resolve("a", in: EvaluationContext()) }
        }
    }

    @Test func aTimeOutOrAnyOtherErrorIsUnreachableAndCancellationIsNoFailure() throws {
        let expected = PostHogVendor.Failure.unreachable

        let timedOut = try PostHogVendor.Failure(Afluent.TimeoutError.timedOut(duration: Duration.seconds(30)))
        let other = try PostHogVendor.Failure(URLError(.notConnectedToInternet))

        #expect(timedOut == expected)
        #expect(other == expected)
        #expect(throws: CancellationError.self) {
            try PostHogVendor.Failure(CancellationError())
        }
    }

    @Test func anEvaluationThatTakesLongerThan30SecondsFailsAsUnreachable() async throws {
        try await withTestContainer {
            let clock = TestClock<Duration>()
            // Never sent: PostHog doesn't answer, so only the time running out ends the request.
            let answer = SingleValueSubject<RESTServiceResponse>()
            let restService = MockRESTService()
            given(restService).request(.any, method: .any, body: .any, requestModifier: .any).willProduce { _, _, _, _ in
                DeferredTask { try await answer.execute() }.eraseToAnyUnitOfWork()
            }
            Container.postHogFlagsTransport.register { MockRESTServiceTransport() }
            Container.postHogFlagsClock.register { AnyClock(clock) }
            Container.analyticsClient.register { MockAnalyticsClient() }
            Container.sharingRecordStore.useProduction()
            Container.RESTService.register { _ in restService }
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.RESTServiceClock.register { AnyClock(ImmediateClock()) }
            let sut = try PostHogVendor(projectToken: "phc_test", host: #URL("https://us.i.posthog.com"))
            let expected = PostHogVendor.Status.failed(.unreachable)

            let evaluating = Task { try? await sut.refresh(for: UUID()).execute() }
            try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(30))
            await clock.advance(by: .seconds(29))
            try? await wait(until: sut.status != .notLoaded, timeout: .milliseconds(100))
            let actualBefore = sut.status
            await clock.advance(by: .seconds(1))
            try await wait(until: sut.status != .notLoaded, timeout: .seconds(30))
            await evaluating.value

            #expect(actualBefore == .notLoaded)
            #expect(sut.status == expected)
        }
    }
}
