import Afluent
import AfluentTesting
import Clocks
import DependencyInjection
import Foundation
import Mockable
import OSLogClient
@testable import RemoteLogging
import Synchronization
import SharingRecord
import Testing
import UsageAnalytics

// The real shipper over a mocked polling, consent and ingest, on a TestClock. The polling hands the
// test the driver the shipper starts, and the test hands that driver entries as OSLogClient would.
// The consent is asked at once and every 10 seconds, and a batch goes a minute after the last; each
// test advances the clock a minute at a time and, between steps, gives the pipeline up to a tenth
// of a second to take in what the step let through, until what it waits for happens or an hour of
// the clock has passed. Entries are dated by the real clock, after the shipper started the driver.
@Suite(.timeLimit(.minutes(1)))
struct LogShipperTests {
    @Test func withNoTokenNothingIsStartedOrSent() async {
        await withTestContainer {
            let polling = MockLogPolling()
            let analytics = MockAnalyticsClient()
            let ingest = MockAxiomIngestService()
            Container.logPolling.register { polling }
            Container.analyticsClient.register { analytics }
            Container.axiomIngestService.register { ingest }
            Container.remoteLoggingClock.register { AnyClock(TestClock<Duration>()) }
            Container.sharingRecordStore.useProduction()
            Container.remoteLoggingFlagClient.useProduction()
            Container.logShipper.useProduction()
            let configuration = LogShippingConfiguration(
                token: nil,
                dataset: "headfront",
                subsystems: ["CloudSync"],
                context: RemoteLogContext(appVersion: "1.0 (42)", osVersion: "iOS 26.2", deviceFamily: "iPhone")
            )
            let sut = Container.logShipper()

            await sut.run(configuration)

            verify(analytics).isGranted.called(.never)
            verify(polling).start(.any).called(.never)
            verify(ingest).ingest(.any, into: .any).called(.never)
        }
    }

    @Test func theEntriesTheDriverQueuesGoInABatchAMinuteAfterTheLast() async throws {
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
                sent.withLock { $0.append(entries) }
                return DeferredTask {}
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

            let running = Task { await sut.run(configuration) }
            try await wait(until: started.withLock { $0 != nil }, timeout: .seconds(30))
            let driver = try #require(started.withLock { $0 })
            let date = Date()
            driver.process(level: .error, subsystem: "CloudSync", category: "DeviceSync", date: date, message: "A pass failed: <private>")
            driver.process(level: .notice, subsystem: "CloudSync", category: "DeviceSync", date: date, message: "Fetched 3 records")
            let expected = [[
                RemoteLogEntry(
                    date: date,
                    level: .error,
                    subsystem: "CloudSync",
                    category: "DeviceSync",
                    message: "A pass failed: <private>",
                    context: context
                ),
                RemoteLogEntry(
                    date: date,
                    level: .notice,
                    subsystem: "CloudSync",
                    category: "DeviceSync",
                    message: "Fetched 3 records",
                    context: context
                )
            ]]
            for _ in 0 ..< 60 where sent.withLock({ $0.isEmpty }) {
                await clock.advance(by: .seconds(60))
                try? await wait(until: sent.withLock { !$0.isEmpty }, timeout: .milliseconds(100))
            }
            running.cancel()
            await running.value

            #expect(sent.withLock { $0 } == expected)
        }
    }

    @Test func anEntryLoggedWhileSharingAndHandedOverAfterALaterCheckStillGoes() async throws {
        try await withTestContainer {
            let context = RemoteLogContext(appVersion: "1.0 (42)", osVersion: "iOS 26.2", deviceFamily: "iPhone")
            let starts = Mutex<[RemoteLogDriver]>([])
            let sent = Mutex<[[String]]>([])
            let polling = MockLogPolling()
            let analytics = MockAnalyticsClient()
            let ingest = MockAxiomIngestService()
            given(analytics).isGranted.willReturn(true)
            given(polling).start(.any).willProduce { driver in
                if let driver = driver as? RemoteLogDriver {
                    starts.withLock { $0.append(driver) }
                }
            }
            given(polling).stop(.any).willReturn()
            given(ingest).ingest(.any, into: .any).willProduce { entries, _ in
                sent.withLock { $0.append(entries.map(\.message)) }
                return DeferredTask {}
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
            let expected = [["Logged before the check"]]
            let sut = Container.logShipper()

            // OSLogClient hands over what was logged since its last read, so an entry often reaches
            // the driver after a later check than the one before it was logged.
            let running = Task { await sut.run(configuration) }
            try await wait(until: !starts.withLock { $0.isEmpty }, timeout: .seconds(30))
            let driver = try #require(starts.withLock { $0.first })
            let loggedAt = Date()
            for _ in 0 ..< 60 where starts.withLock({ $0.count }) < 2 {
                await clock.advance(by: .seconds(10))
                try? await wait(until: starts.withLock { $0.count } >= 2, timeout: .milliseconds(100))
            }
            driver.process(level: .error, subsystem: "CloudSync", category: "DeviceSync", date: loggedAt, message: "Logged before the check")
            for _ in 0 ..< 60 where sent.withLock({ $0.isEmpty }) {
                await clock.advance(by: .seconds(60))
                try? await wait(until: !sent.withLock { $0.isEmpty }, timeout: .milliseconds(100))
            }
            running.cancel()
            await running.value

            #expect(sent.withLock { $0 } == expected)
        }
    }

    @Test func aHundredEntriesGoAtOnceWithoutWaitingForTheMinute() async throws {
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
                sent.withLock { $0.append(entries) }
                return DeferredTask {}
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

            let running = Task { await sut.run(configuration) }
            try await wait(until: started.withLock { $0 != nil }, timeout: .seconds(30))
            let driver = try #require(started.withLock { $0 })
            let date = Date()
            for index in 0 ..< 101 {
                driver.process(level: .error, subsystem: "CloudSync", category: "DeviceSync", date: date, message: "Entry \(index)")
            }
            let expected = [(0 ..< 100).map { "Entry \($0)" }]
            try await wait(until: sent.withLock { !$0.isEmpty }, timeout: .seconds(30))
            running.cancel()
            await running.value

            #expect(sent.withLock { $0.prefix(1).map { $0.map(\.message) } } == expected)
        }
    }

    @Test func entriesASendFailedToDeliverGoWithTheNextBatchAndThoseDeliveredDont() async throws {
        try await withTestContainer {
            let context = RemoteLogContext(appVersion: "1.0 (42)", osVersion: "iOS 26.2", deviceFamily: "iPhone")
            let started = Mutex<RemoteLogDriver?>(nil)
            let sent = Mutex<[[String]]>([])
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
                    sent.append(entries.map(\.message))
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
            let expected = [["First"], ["First", "Second"], ["Third"]]
            let sut = Container.logShipper()

            let running = Task { await sut.run(configuration) }
            try await wait(until: started.withLock { $0 != nil }, timeout: .seconds(30))
            let driver = try #require(started.withLock { $0 })
            for (round, message) in ["First", "Second", "Third"].enumerated() {
                driver.process(level: .error, subsystem: "CloudSync", category: "DeviceSync", date: Date(), message: message)
                for _ in 0 ..< 60 where sent.withLock({ $0.count }) <= round {
                    await clock.advance(by: .seconds(60))
                    try? await wait(until: sent.withLock { $0.count } > round, timeout: .milliseconds(100))
                }
            }
            running.cancel()
            await running.value

            #expect(sent.withLock { $0 } == expected)
        }
    }

    @Test func cancellingTheRunEndsItAndTakesTheDriverOffThePolling() async throws {
        try await withTestContainer {
            let started = Mutex<RemoteLogDriver?>(nil)
            let polling = MockLogPolling()
            let analytics = MockAnalyticsClient()
            let ingest = MockAxiomIngestService()
            given(analytics).isGranted.willReturn(true)
            given(polling).start(.any).willProduce { driver in
                started.withLock { $0 = driver as? RemoteLogDriver }
            }
            given(polling).stop(.any).willReturn()
            let clock = TestClock<Duration>()
            Container.logPolling.register { polling }
            Container.analyticsClient.register { analytics }
            Container.axiomIngestService.register { ingest }
            Container.remoteLoggingClock.register { AnyClock(clock) }
            Container.sharingRecordStore.useProduction()
            Container.remoteLoggingFlagClient.useProduction()
            Container.logShipper.useProduction()
            let configuration = LogShippingConfiguration(
                token: "xaat-0123",
                dataset: "headfront",
                subsystems: ["CloudSync"],
                context: RemoteLogContext(appVersion: "1.0 (42)", osVersion: "iOS 26.2", deviceFamily: "iPhone")
            )
            let sut = Container.logShipper()
            let ended = Mutex(false)

            let running = Task {
                await sut.run(configuration)
                ended.withLock { $0 = true }
            }
            try await wait(until: started.withLock { $0 != nil }, timeout: .seconds(30))
            running.cancel()
            await running.value

            #expect(ended.withLock { $0 })
            verify(polling).stop(.any).called(.once)
        }
    }
}
