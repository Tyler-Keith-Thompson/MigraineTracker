import Afluent
import AfluentTesting
import Clocks
import DependencyInjection
import Foundation
import Mockable
import OSLogClient
@testable import RemoteLogging
import SharingRecord
import Synchronization
import Testing
import UsageAnalytics

// The real shipper over a mocked polling, consent and ingest, on a TestClock, recording into the real
// sharing record in memory. Entries are dated by the real clock, after the shipper started the
// driver. The clock is advanced a minute at a time, the time a batch waits, until what the test
// waits for happens or an hour of the clock has passed.
@Suite(.timeLimit(.minutes(1)))
struct LogShipperSharingRecordTests {
    @Test func eachLineAxiomTakesIsRecordedAsItWasSentAndOneItDidntTakeIsNotUntilItIs() async throws {
        try await withTestContainer {
            let context = RemoteLogContext(appVersion: "1.0 (42)", osVersion: "iOS 26.2", deviceFamily: "iPhone")
            let started = Mutex<RemoteLogDriver?>(nil)
            let sent = Mutex<[[RemoteLogEntry]]>([])
            let polling = MockLogPolling()
            let analytics = MockAnalyticsClient()
            let ingest = MockAxiomIngestService()
            given(analytics).isGranted.willReturn(true)
            given(polling).start(.any).willProduce { driver in
                started.withLock { $0 = driver as? RemoteLogDriver }
            }
            given(polling).stop(.any).willReturn()
            given(ingest).ingest(.any, into: .any).willProduce { entries, _ in
                let attempt = sent.withLock { sent in
                    sent.append(entries)
                    return sent.count
                }
                return DeferredTask {
                    if attempt == 1 {
                        throw URLError(.notConnectedToInternet)
                    }
                }
            }
            let clock = TestClock<Duration>()
            Container.logPolling.register { polling }
            Container.analyticsClient.register { analytics }
            Container.axiomIngestService.register { ingest }
            Container.remoteLoggingClock.register { AnyClock(clock) }
            Container.sharingRecordStore.useProduction()
            Container.remoteLoggingFlagClient.useProduction()
            Container.logShipper.useProduction()
            let configuration = LogShippingConfiguration(token: "xaat-0123", dataset: "headfront", subsystems: ["CloudSync"], context: context)
            let sut = Container.logShipper()
            let record = Container.sharingRecordStore()

            let running = Task { await sut.run(configuration) }
            try await wait(until: started.withLock { $0 != nil }, timeout: .seconds(30))
            let driver = try #require(started.withLock { $0 })
            // Dated by the real clock, as the driver sends only what was logged since the person was
            // seen sharing.
            let date = Date()
            let time = date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
            driver.process(level: .error, subsystem: "CloudSync", category: "DeviceSync", date: date, message: "A pass failed: <private>")
            for _ in 0 ..< 60 where sent.withLock({ $0.isEmpty }) {
                await clock.advance(by: .seconds(60))
                try? await wait(until: !sent.withLock { $0.isEmpty }, timeout: .milliseconds(100))
            }
            let afterFailure = try await record.items().execute()
            driver.process(level: .notice, subsystem: "CloudSync", category: "DeviceSync", date: date, message: "Fetched 3 records")
            for _ in 0 ..< 60 where sent.withLock({ $0.count }) < 2 {
                await clock.advance(by: .seconds(60))
                try? await wait(until: sent.withLock { $0.count } >= 2, timeout: .milliseconds(100))
            }
            try await wait(until: ((try? await record.items().execute()) ?? []).count == 2, timeout: .seconds(30))
            running.cancel()
            await running.value
            let expected: [NSDictionary] = [
                [
                    "_time": time, "level": "notice", "subsystem": "CloudSync", "category": "DeviceSync",
                    "message": "Fetched 3 records", "appVersion": "1.0 (42)", "osVersion": "iOS 26.2", "deviceFamily": "iPhone"
                ],
                [
                    "_time": time, "level": "error", "subsystem": "CloudSync", "category": "DeviceSync",
                    "message": "A pass failed: <private>", "appVersion": "1.0 (42)", "osVersion": "iOS 26.2", "deviceFamily": "iPhone"
                ]
            ]

            let items = try await record.items().execute()

            let actual = try items.map { try #require(try JSONSerialization.jsonObject(with: $0.json) as? NSDictionary) }
            #expect(afterFailure.isEmpty)
            #expect(Set(actual) == Set(expected))
            #expect(items.map(\.destination) == [.axiom, .axiom])
            #expect(items.map(\.kind) == [.logLine, .logLine])
        }
    }
}
