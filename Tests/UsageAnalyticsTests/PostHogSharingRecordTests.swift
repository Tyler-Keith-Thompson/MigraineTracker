import Afluent
import Clocks
import DependencyInjection
import Events
import Foundation
import HTTPDestinations
import Logging
import Mockable
import RESTServiceURLSession
import SharingRecord
import Synchronization
import SwiftUITracking
import Testing
import TrackingPlans
import URLMacro
@testable import UsageAnalytics

// The real destination over a mocked transport, recording into a mocked sharing record whose
// record(_:) hands the test what it was given, or into the real one in memory. The destination
// records before its work ends, so each test reads what was recorded as soon as the work returns:
// nothing is left running that could record later. Each test has a defaults suite of its own, named
// after it and unique to the run, removed when the test ends; retries wait on a TestClock.
@Suite(.timeLimit(.minutes(1)))
struct PostHogSharingRecordTests {
    @Test func eachEventPostHogTakesIsRecordedByteForByteAsItWasSentBeforeTheBatchCountsAsTaken() async throws {
        let suiteName = "PostHogSharingRecordTests.taken.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let anonymousID = try #require(UUID(uuidString: "8B1E2D44-5F3A-4C6B-9D7E-0A1B2C3D4E5F"))
        defaults.set(try JSONEncoder().encode(AnonymousIDTimeline().starting(anonymousID, at: .distantPast)), forKey: AnonymousIDStore.key)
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
            let switchID = try #require(UUID(uuidString: "11111111-2222-4333-8444-555555555555"))
            let screenID = try #require(UUID(uuidString: "66666666-7777-4888-8999-AAAAAAAAAAAA"))
            let sentAt = Date(timeIntervalSince1970: 1_797_465_600)
            let batch = [
                EventRecord(id: switchID, event: SyncSwitched(enabled: true), timestamp: sentAt, sourceLocation: nil),
                EventRecord(id: screenID, event: ScreenViewed(screen: "Home"), timestamp: sentAt.addingTimeInterval(1), sourceLocation: nil)
            ]

            try await sut.receive(batch).execute()

            let body = try #require(sent.withLock { $0.first })
            let calls = recorded.withLock { $0 }
            let items = try #require(calls.first)
            let rebuilt = Data(#"{"api_key":"phc_test","batch":["#.utf8) + items.map(\.json).joined(separator: Data(",".utf8)) + Data("]}".utf8)
            #expect(calls.count == 1)
            #expect(rebuilt == body)
            #expect(items.map(\.id) == [switchID, screenID])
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
        defaults.set(try JSONEncoder().encode(AnonymousIDTimeline().starting(UUID(), at: .distantPast)), forKey: AnonymousIDStore.key)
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
        defaults.set(try JSONEncoder().encode(AnonymousIDTimeline().starting(UUID(), at: .distantPast)), forKey: AnonymousIDStore.key)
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

            #expect(attempts.withLock { $0 } == 2)
            #expect(recorded.withLock { $0.map(\.count) } == [1])
        }
    }

    // A process that ends after PostHog took a batch, and before the record store let it go, sends it
    // again after the relaunch: the same records, by a new destination. PostHog keeps it once by its
    // uuid, and the record keeps it once by the record's identifier.
    @Test func anEventPostHogTakesAgainAfterARelaunchIsRecordedOnce() async throws {
        let suiteName = "PostHogSharingRecordTests.again.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(try JSONEncoder().encode(AnonymousIDTimeline().starting(UUID(), at: .distantPast)), forKey: AnonymousIDStore.key)
        try await withTestContainer {
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willProduce { _, _ in
                RESTServiceResponse(data: Data(), response: HTTPResponse(status: .ok), url: #URL("https://us.i.posthog.com/batch/"))
            }
            Container.analyticsDefaults.register { defaults }
            Container.postHogTransport.register { transport }
            Container.analyticsClock.register { AnyClock(TestClock<Duration>()) }
            Container.sharingRecordStore.useProduction()
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            let record = Container.sharingRecordStore()
            let beforeRelaunch = try PostHogDestination(projectToken: "phc_test", host: #URL("https://us.i.posthog.com"))
            let afterRelaunch = try PostHogDestination(projectToken: "phc_test", host: #URL("https://us.i.posthog.com"))
            let recordID = try #require(UUID(uuidString: "11111111-2222-4333-8444-555555555555"))
            // A minute ago, inside the record's 30 days.
            let batch = [EventRecord(id: recordID, event: QuietHoursPicked(), timestamp: Date().addingTimeInterval(-60), sourceLocation: nil)]

            try await beforeRelaunch.receive(batch).execute()
            let afterFirst = try await record.items().execute()
            try await afterRelaunch.receive(batch).execute()

            let actual = try await record.items().execute()
            #expect(afterFirst.map(\.id) == [recordID])
            #expect(actual.map(\.id) == [recordID])
            verify(transport).send(.any, body: .any).called(2)
        }
    }

    // PostHog took the batch, so its record is kept whatever ends the delivery while it is written.
    @Test func theRecordingOfABatchPostHogTookIsntCancelledWithTheDelivery() async throws {
        let suiteName = "PostHogSharingRecordTests.cancelled.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(try JSONEncoder().encode(AnonymousIDTimeline().starting(UUID(), at: .distantPast)), forKey: AnonymousIDStore.key)
        try await withTestContainer {
            let recordingStarted = SingleValueSubject<Void>()
            let releaseRecording = SingleValueSubject<Void>()
            let recordingCancelled = Mutex<Bool?>(nil)
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willProduce { _, _ in
                RESTServiceResponse(data: Data(), response: HTTPResponse(status: .ok), url: #URL("https://us.i.posthog.com/batch/"))
            }
            let sharingRecord = MockSharingRecordStore()
            given(sharingRecord).record(.any).willProduce { _ in
                DeferredTask {
                    try? recordingStarted.send()
                    try? await releaseRecording.execute()
                    recordingCancelled.withLock { $0 = Task.isCancelled }
                }
            }
            Container.analyticsDefaults.register { defaults }
            Container.postHogTransport.register { transport }
            Container.analyticsClock.register { AnyClock(TestClock<Duration>()) }
            Container.sharingRecordStore.register { sharingRecord }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            let sut = try PostHogDestination(projectToken: "phc_test", host: #URL("https://us.i.posthog.com"))
            let batch = [EventRecord(event: QuietHoursPicked(), timestamp: Date(timeIntervalSince1970: 1_797_465_600), sourceLocation: nil)]

            let receiving = Task { try await sut.receive(batch).execute() }
            try await recordingStarted.execute()
            receiving.cancel()
            try releaseRecording.send()
            _ = try? await receiving.value

            let actual = recordingCancelled.withLock { $0 }
            #expect(actual == false)
        }
    }

    @Test func aRequestWhoseBodyIsntWhatWasWrittenForItsRecordsNotesNothing() throws {
        let suiteName = "PostHogSharingRecordTests.mismatch.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(try JSONEncoder().encode(AnonymousIDTimeline().starting(UUID(), at: .distantPast)), forKey: AnonymousIDStore.key)
        let plan = try TrackingPlan()
        let record = EventRecord(event: QuietHoursPicked(), timestamp: Date(timeIntervalSince1970: 1_797_465_600), sourceLocation: nil)
        let response = HTTPTransportResponse(head: HTTPResponse(status: .ok), body: Data())
        var actualMatching: [SharedItem]?
        var actualAltered: [SharedItem]?
        var actualUnwritten: [SharedItem]?
        var actualPartlyWritten: [SharedItem]?
        try withTestContainer {
            Container.analyticsDefaults.register { defaults }
            let taken = TakenEvents()
            let sut = PostHogBatchEncoder(projectToken: "phc_test", plan: plan, anonymousIDs: AnonymousIDStore(), taken: taken)
            let request = try #require(sut.requests(for: [record]).requests.first)
            var altered = request
            altered.body = EncodedBatch(body: request.body.body + Data(" ".utf8), contentType: request.body.contentType)
            let unwritten = EncodedRequest(body: request.body, recordIDs: [UUID()])
            // Its body is the written record's event alone, but it names a record never written too.
            let partlyWritten = EncodedRequest(body: request.body, recordIDs: [record.id, UUID()])

            sut.didReceive(response, for: altered)
            actualAltered = taken.items(of: [record.id])
            _ = sut.requests(for: [record])
            sut.didReceive(response, for: unwritten)
            actualUnwritten = taken.items(of: [record.id] + unwritten.recordIDs)
            _ = sut.requests(for: [record])
            sut.didReceive(response, for: partlyWritten)
            actualPartlyWritten = taken.items(of: partlyWritten.recordIDs)
            _ = sut.requests(for: [record])
            sut.didReceive(response, for: request)
            actualMatching = taken.items(of: [record.id])
        }

        #expect(actualAltered == [])
        #expect(actualUnwritten == [])
        #expect(actualPartlyWritten == [])
        #expect(actualMatching?.map(\.id) == [record.id])
    }
}
