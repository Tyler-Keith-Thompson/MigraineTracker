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

// The real vendor running over a mocked consent (AnalyticsClient's anonymousID: nil while the person
// doesn't share) and a mocked transport, on a TestClock. The consent is asked at once and every 10
// seconds; each test steps the clock 10 seconds at a time and, between steps, gives the run up to a
// tenth of a second to act on what the step let through, until what it waits for happens or the
// steps run out.
@Suite(.timeLimit(.minutes(1)))
struct PostHogVendorConsentTests {
    @Test func whileThePersonDoesntShareNoRequestIsMadeAndEveryFlagReadsItsDefault() async throws {
        try await withTestContainer {
            let consentChecks = Mutex(0)
            let transport = MockRESTServiceTransport()
            let analytics = MockAnalyticsClient()
            given(analytics).anonymousID.willProduce {
                consentChecks.withLock { $0 += 1 }
                return nil
            }
            let clock = TestClock<Duration>()
            Container.postHogFlagsTransport.register { transport }
            Container.postHogFlagsClock.register { AnyClock(clock) }
            Container.analyticsClient.register { analytics }
            Container.sharingRecordStore.useProduction()
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.RESTServiceClock.register { AnyClock(ImmediateClock()) }
            let vendor = try PostHogVendor(projectToken: "phc_test", host: #URL("https://us.i.posthog.com"))
            let sut = FlagClient(vendor: vendor)
            let expected = FlagEvaluation(value: "notice", reason: .error(.vendorNotReady))

            let running = Task { await vendor.run() }
            for _ in 0 ..< 60 where consentChecks.withLock({ $0 }) < 10 {
                await clock.advance(by: .seconds(10))
                try? await wait(until: consentChecks.withLock { $0 } >= 10, timeout: .milliseconds(100))
            }
            let actual = sut.evaluation(of: FeatureFlag("remote-log-level", default: "notice"))
            running.cancel()
            await running.value

            #expect(consentChecks.withLock { $0 } >= 10)
            #expect(actual == expected)
            verify(transport).send(.any, body: .any).called(.never)
        }
    }

    @Test func whileThePersonSharesTheFlagsAreAskedForAtOnceUnderTheirIDAndAgainEachInterval() async throws {
        try await withTestContainer {
            let sentIDs = Mutex<[String]>([])
            let anonymousID = try #require(UUID(uuidString: "6F1C2A9E-3B7D-4E10-9A55-0C3D2E1F4B6A"))
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willProduce { _, body in
                let object = try JSONSerialization.jsonObject(with: body ?? Data()) as? [String: Any]
                sentIDs.withLock { $0.append(object?["distinct_id"] as? String ?? "") }
                return RESTServiceResponse(
                    data: Data(#"{"flags": {"remote-log-level": {"enabled": true, "variant": "info"}}}"#.utf8),
                    response: HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"]),
                    url: #URL("https://us.i.posthog.com/flags?v=2")
                )
            }
            let analytics = MockAnalyticsClient()
            given(analytics).anonymousID.willReturn(anonymousID)
            let clock = TestClock<Duration>()
            Container.postHogFlagsTransport.register { transport }
            Container.postHogFlagsClock.register { AnyClock(clock) }
            Container.analyticsClient.register { analytics }
            Container.sharingRecordStore.useProduction()
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.RESTServiceClock.register { AnyClock(ImmediateClock()) }
            let vendor = try PostHogVendor(projectToken: "phc_test", host: #URL("https://us.i.posthog.com"))
            let sut = FlagClient(vendor: vendor)
            let expectedEvaluation = FlagEvaluation(value: "info", reason: .resolved(by: "PostHog"))

            let running = Task { await vendor.run(refreshingEvery: .seconds(60)) }
            try await wait(until: vendor.status == .ready, timeout: .seconds(30))
            let actualEvaluation = sut.evaluation(of: FeatureFlag("remote-log-level", default: "notice"))
            // Five checks inside the minute ask for nothing.
            for _ in 0 ..< 5 {
                await clock.advance(by: .seconds(10))
                try? await wait(until: sentIDs.withLock { $0.count } > 1, timeout: .milliseconds(100))
            }
            let actualWithinTheMinute = sentIDs.withLock { $0.count }
            for _ in 0 ..< 60 where sentIDs.withLock({ $0.count }) < 2 {
                await clock.advance(by: .seconds(10))
                try? await wait(until: sentIDs.withLock { $0.count } >= 2, timeout: .milliseconds(100))
            }
            running.cancel()
            await running.value

            #expect(actualEvaluation == expectedEvaluation)
            #expect(actualWithinTheMinute == 1)
            #expect(sentIDs.withLock { $0 } == ["6F1C2A9E-3B7D-4E10-9A55-0C3D2E1F4B6A", "6F1C2A9E-3B7D-4E10-9A55-0C3D2E1F4B6A"])
            #expect(clock.now == TestClock<Duration>.Instant(offset: .seconds(60)))
        }
    }

    @Test func aFailedEvaluationIsAskedForAgainAMinuteLaterRatherThanAtTheInterval() async throws {
        try await withTestContainer {
            let attempts = Mutex(0)
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willProduce { _, _ in
                attempts.withLock { $0 += 1 }
                return RESTServiceResponse(
                    data: Data(),
                    response: HTTPResponse(status: .internalServerError),
                    url: #URL("https://us.i.posthog.com/flags?v=2")
                )
            }
            let analytics = MockAnalyticsClient()
            given(analytics).anonymousID.willReturn(UUID())
            let clock = TestClock<Duration>()
            Container.postHogFlagsTransport.register { transport }
            Container.postHogFlagsClock.register { AnyClock(clock) }
            Container.analyticsClient.register { analytics }
            Container.sharingRecordStore.useProduction()
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.RESTServiceClock.register { AnyClock(ImmediateClock()) }
            let sut = try PostHogVendor(projectToken: "phc_test", host: #URL("https://us.i.posthog.com"))

            let running = Task { await sut.run(refreshingEvery: .seconds(3600)) }
            try await wait(until: attempts.withLock { $0 } == 1, timeout: .seconds(30))
            for _ in 0 ..< 60 where attempts.withLock({ $0 }) < 2 {
                await clock.advance(by: .seconds(10))
                try? await wait(until: attempts.withLock { $0 } >= 2, timeout: .milliseconds(100))
            }
            running.cancel()
            await running.value

            #expect(attempts.withLock { $0 } == 2)
            #expect(clock.now == TestClock<Duration>.Instant(offset: .seconds(60)))
            #expect(sut.status == .failed(.serverError))
        }
    }

    @Test func optingOutForgetsEveryFlagAndStopsAskingAndOptingInAgainAsksAtOnceUnderTheNewID() async throws {
        try await withTestContainer {
            let first = try #require(UUID(uuidString: "6F1C2A9E-3B7D-4E10-9A55-0C3D2E1F4B6A"))
            let second = try #require(UUID(uuidString: "0B9E5D1C-7A42-4F3B-8C6D-2E1A0F9B8C7D"))
            let consent = Mutex<UUID?>(first)
            let consentChecks = Mutex(0)
            let sentIDs = Mutex<[String]>([])
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willProduce { _, body in
                let object = try JSONSerialization.jsonObject(with: body ?? Data()) as? [String: Any]
                sentIDs.withLock { $0.append(object?["distinct_id"] as? String ?? "") }
                return RESTServiceResponse(
                    data: Data(#"{"flags": {"remote-log-level": {"enabled": true, "variant": "debug"}}}"#.utf8),
                    response: HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"]),
                    url: #URL("https://us.i.posthog.com/flags?v=2")
                )
            }
            let analytics = MockAnalyticsClient()
            given(analytics).anonymousID.willProduce {
                consentChecks.withLock { $0 += 1 }
                return consent.withLock { $0 }
            }
            let clock = TestClock<Duration>()
            Container.postHogFlagsTransport.register { transport }
            Container.postHogFlagsClock.register { AnyClock(clock) }
            Container.analyticsClient.register { analytics }
            Container.sharingRecordStore.useProduction()
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.RESTServiceClock.register { AnyClock(ImmediateClock()) }
            let vendor = try PostHogVendor(projectToken: "phc_test", host: #URL("https://us.i.posthog.com"))
            let sut = FlagClient(vendor: vendor)
            let flag = FeatureFlag("remote-log-level", default: "notice")
            let expectedWhileOut = FlagEvaluation(value: "notice", reason: .error(.vendorNotReady))
            var changes = vendor.changes.makeAsyncIterator()

            let running = Task { await vendor.run(refreshingEvery: .seconds(3600)) }
            try await wait(until: vendor.status == .ready, timeout: .seconds(30))
            let actualWhileIn = sut.evaluation(of: flag).value
            consent.withLock { $0 = nil }
            for _ in 0 ..< 60 where vendor.status != .notLoaded {
                await clock.advance(by: .seconds(10))
                try? await wait(until: vendor.status == .notLoaded, timeout: .milliseconds(100))
            }
            let actualWhileOut = sut.evaluation(of: flag)
            let checksWhenOut = consentChecks.withLock { $0 }
            for _ in 0 ..< 60 where consentChecks.withLock({ $0 }) < checksWhenOut + 5 {
                await clock.advance(by: .seconds(10))
                try? await wait(until: consentChecks.withLock { $0 } >= checksWhenOut + 5, timeout: .milliseconds(100))
            }
            let sentWhileOut = sentIDs.withLock { $0.count }
            consent.withLock { $0 = second }
            for _ in 0 ..< 60 where sentIDs.withLock({ $0.count }) < 2 {
                await clock.advance(by: .seconds(10))
                try? await wait(until: sentIDs.withLock { $0.count } >= 2, timeout: .milliseconds(100))
            }
            running.cancel()
            await running.value
            let firstChange = try await changes.next()
            let forgetting = try await changes.next()
            let answeringAgain = try await changes.next()

            #expect(actualWhileIn == "debug")
            #expect(actualWhileOut == expectedWhileOut)
            #expect(sentWhileOut == 1)
            #expect(sentIDs.withLock { $0 } == ["6F1C2A9E-3B7D-4E10-9A55-0C3D2E1F4B6A", "0B9E5D1C-7A42-4F3B-8C6D-2E1A0F9B8C7D"])
            #expect([firstChange, forgetting, answeringAgain] == ["remote-log-level", "remote-log-level", "remote-log-level"])
            #expect(sut.evaluation(of: flag).value == "debug")
        }
    }

    @Test func anAnswerThatLandsAfterTheFlagsWereForgottenChangesNothing() throws {
        var sut = FlagState()
        let generation = sut.generation
        let outcome = Outcome.evaluated(["a": PostHogFlag(value: .bool(true), payload: nil)], isPartial: false)

        _ = sut.forget()
        let changed = try sut.record(outcome, sentIn: generation)

        #expect(changed.isEmpty)
        #expect(sut.status == .notLoaded)
        #expect(throws: VendorError.notReady) {
            try sut.value(of: "a")
        }
    }

    @Test func forgettingDropsEveryFlagAndPayloadAndAFailureThatLandsAfterChangesNothing() throws {
        var sut = FlagState()
        _ = try sut.record(.evaluated(["a": PostHogFlag(value: .bool(true), payload: .int(30))], isPartial: false), sentIn: sut.generation)
        let generation = sut.generation

        let forgotten = sut.forget()
        let changed = try sut.record(.failed(.unreachable), sentIn: generation)

        #expect(forgotten == ["a"])
        #expect(changed.isEmpty)
        #expect(sut.status == .notLoaded)
        #expect(sut.payload(of: "a") == nil)
    }

    @Test func anIdentifierThatChangesBetweenTwoChecksIsAskedForAtTheNextCheck() async throws {
        try await withTestContainer {
            let first = try #require(UUID(uuidString: "6F1C2A9E-3B7D-4E10-9A55-0C3D2E1F4B6A"))
            let second = try #require(UUID(uuidString: "0B9E5D1C-7A42-4F3B-8C6D-2E1A0F9B8C7D"))
            let consent = Mutex<UUID?>(first)
            let sentIDs = Mutex<[String]>([])
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willProduce { _, body in
                let object = try JSONSerialization.jsonObject(with: body ?? Data()) as? [String: Any]
                sentIDs.withLock { $0.append(object?["distinct_id"] as? String ?? "") }
                return RESTServiceResponse(
                    data: Data(#"{"flags": {}}"#.utf8),
                    response: HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"]),
                    url: #URL("https://us.i.posthog.com/flags?v=2")
                )
            }
            let analytics = MockAnalyticsClient()
            given(analytics).anonymousID.willProduce { consent.withLock { $0 } }
            let clock = TestClock<Duration>()
            Container.postHogFlagsTransport.register { transport }
            Container.postHogFlagsClock.register { AnyClock(clock) }
            Container.analyticsClient.register { analytics }
            Container.sharingRecordStore.useProduction()
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.RESTServiceClock.register { AnyClock(ImmediateClock()) }
            let sut = try PostHogVendor(projectToken: "phc_test", host: #URL("https://us.i.posthog.com"))
            let expected = ["6F1C2A9E-3B7D-4E10-9A55-0C3D2E1F4B6A", "0B9E5D1C-7A42-4F3B-8C6D-2E1A0F9B8C7D"]

            let running = Task { await sut.run(refreshingEvery: .seconds(3600)) }
            try await wait(until: sut.status == .ready, timeout: .seconds(30))
            consent.withLock { $0 = second }
            for _ in 0 ..< 60 where sentIDs.withLock({ $0.count }) < 2 {
                await clock.advance(by: .seconds(10))
                try? await wait(until: sentIDs.withLock { $0.count } >= 2, timeout: .milliseconds(100))
            }
            running.cancel()
            await running.value

            #expect(sentIDs.withLock { $0 } == expected)
            #expect(clock.now == TestClock<Duration>.Instant(offset: .seconds(10)))
        }
    }
}
