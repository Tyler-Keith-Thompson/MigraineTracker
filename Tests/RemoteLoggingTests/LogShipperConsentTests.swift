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

// The real shipper over a mocked polling, consent and ingest, on a TestClock, as LogShipperTests
// runs it: the polling hands the test the driver, the clock advanced a step at a time, the pipeline
// given up to a tenth of a second between steps. These pin the person's consent: the driver started
// only while they share, nothing queued or sent without it, and what waits dropped once it's
// withdrawn.
@Suite(.timeLimit(.minutes(1)))
struct LogShipperConsentTests {
    @Test func whileThePersonDoesntShareTheDriverIsntStartedAndNothingIsSent() async {
        await withTestContainer {
            let consentChecks = Mutex(0)
            let polling = MockLogPolling()
            let analytics = MockAnalyticsClient()
            let ingest = MockAxiomIngestService()
            given(analytics).isGranted.willProduce {
                consentChecks.withLock { $0 += 1 }
                return false
            }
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

            let running = Task { await sut.run(configuration) }
            for _ in 0 ..< 60 where consentChecks.withLock({ $0 }) < 10 {
                await clock.advance(by: .seconds(10))
                try? await wait(until: consentChecks.withLock { $0 } >= 10, timeout: .milliseconds(100))
            }
            running.cancel()
            await running.value

            #expect(consentChecks.withLock { $0 } >= 10)
            verify(polling).start(.any).called(.never)
            verify(polling).stop(.any).called(.never)
            verify(ingest).ingest(.any, into: .any).called(.never)
        }
    }

    @Test func theConsentIsAskedEveryTenSecondsAndTheDriverStartedAgainEachTimeWhileThePersonShares() async throws {
        try await withTestContainer {
            let starts = Mutex(0)
            let polling = MockLogPolling()
            let analytics = MockAnalyticsClient()
            let ingest = MockAxiomIngestService()
            given(analytics).isGranted.willReturn(true)
            given(polling).start(.any).willProduce { _ in
                starts.withLock { $0 += 1 }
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

            // A step of the clock that comes before the timer sleeps moves nothing, so the clock is
            // stepped until one tick lands; a step of 10 seconds lands one tick and no more.
            let running = Task { await sut.run(configuration) }
            try await wait(until: starts.withLock { $0 } == 1, timeout: .seconds(30))
            for _ in 0 ..< 60 where starts.withLock({ $0 }) < 2 {
                await clock.advance(by: .seconds(10))
                try? await wait(until: starts.withLock { $0 } >= 2, timeout: .milliseconds(100))
            }
            try? await wait(until: starts.withLock { $0 } > 2, timeout: .milliseconds(100))
            let startsAfterOneTick = starts.withLock { $0 }
            running.cancel()
            await running.value

            #expect(startsAfterOneTick == 2)
            verify(ingest).ingest(.any, into: .any).called(.never)
        }
    }

    @Test func turningSharingOffTakesTheDriverOffAndDropsWhatWaitsAndNothingLoggedWhileOffGoes() async throws {
        try await withTestContainer {
            let context = RemoteLogContext(appVersion: "1.0 (42)", osVersion: "iOS 26.2", deviceFamily: "iPhone")
            let granted = Mutex(true)
            let started = Mutex<[RemoteLogDriver]>([])
            let stops = Mutex(0)
            let sent = Mutex<[[String]]>([])
            let polling = MockLogPolling()
            let analytics = MockAnalyticsClient()
            let ingest = MockAxiomIngestService()
            given(analytics).isGranted.willProduce { granted.withLock { $0 } }
            given(polling).start(.any).willProduce { driver in
                if let driver = driver as? RemoteLogDriver {
                    started.withLock { $0.append(driver) }
                }
            }
            given(polling).stop(.any).willProduce { _ in
                stops.withLock { $0 += 1 }
            }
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
            let expected = [["Before off"], ["After on"]]
            let sut = Container.logShipper()

            let running = Task { await sut.run(configuration) }
            try await wait(until: !started.withLock { $0.isEmpty }, timeout: .seconds(30))
            let driver = try #require(started.withLock { $0.first })
            driver.process(level: .error, subsystem: "CloudSync", category: "DeviceSync", date: Date(), message: "Before off")
            for _ in 0 ..< 60 where sent.withLock({ $0.isEmpty }) {
                await clock.advance(by: .seconds(60))
                try? await wait(until: !sent.withLock { $0.isEmpty }, timeout: .milliseconds(100))
            }
            granted.withLock { $0 = false }
            await clock.advance(by: .seconds(10))
            try await wait(until: stops.withLock { $0 } == 1, timeout: .seconds(30))
            driver.process(level: .error, subsystem: "CloudSync", category: "DeviceSync", date: Date(), message: "While off")
            let startsWhileOff = started.withLock { $0.count }
            granted.withLock { $0 = true }
            // Turned back on, but not yet seen by a check: the driver still takes nothing.
            driver.process(level: .error, subsystem: "CloudSync", category: "DeviceSync", date: Date(), message: "Before the check")
            await clock.advance(by: .seconds(10))
            try await wait(until: started.withLock { $0.count } > startsWhileOff, timeout: .seconds(30))
            driver.process(level: .error, subsystem: "CloudSync", category: "DeviceSync", date: Date(), message: "After on")
            for _ in 0 ..< 60 where sent.withLock({ $0.count }) < 2 {
                await clock.advance(by: .seconds(60))
                try? await wait(until: sent.withLock { $0.count } >= 2, timeout: .milliseconds(100))
            }
            running.cancel()
            await running.value

            #expect(sent.withLock { $0 } == expected)
            #expect(started.withLock { $0.allSatisfy { $0 === driver } })
        }
    }

    @Test func anEntryQueuedBeforeSharingWentOffIsntSentOnceItIsBackOn() async throws {
        try await withTestContainer {
            let context = RemoteLogContext(appVersion: "1.0 (42)", osVersion: "iOS 26.2", deviceFamily: "iPhone")
            let granted = Mutex(true)
            let started = Mutex<[RemoteLogDriver]>([])
            let stops = Mutex(0)
            let sent = Mutex<[[String]]>([])
            let polling = MockLogPolling()
            let analytics = MockAnalyticsClient()
            let ingest = MockAxiomIngestService()
            given(analytics).isGranted.willProduce { granted.withLock { $0 } }
            given(polling).start(.any).willProduce { driver in
                if let driver = driver as? RemoteLogDriver {
                    started.withLock { $0.append(driver) }
                }
            }
            given(polling).stop(.any).willProduce { _ in
                stops.withLock { $0 += 1 }
            }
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
            let expected = [["After on"]]
            let sut = Container.logShipper()

            // Off and on again within the batch's minute, so the entry queued first reaches a batch
            // only once sharing is back on.
            let running = Task { await sut.run(configuration) }
            try await wait(until: !started.withLock { $0.isEmpty }, timeout: .seconds(30))
            let driver = try #require(started.withLock { $0.first })
            driver.process(level: .error, subsystem: "CloudSync", category: "DeviceSync", date: Date(), message: "Before off")
            granted.withLock { $0 = false }
            for _ in 0 ..< 3 where stops.withLock({ $0 }) == 0 {
                await clock.advance(by: .seconds(10))
                try? await wait(until: stops.withLock { $0 } == 1, timeout: .milliseconds(100))
            }
            let startsWhileOff = started.withLock { $0.count }
            granted.withLock { $0 = true }
            await clock.advance(by: .seconds(10))
            try await wait(until: started.withLock { $0.count } > startsWhileOff, timeout: .seconds(30))
            driver.process(level: .error, subsystem: "CloudSync", category: "DeviceSync", date: Date(), message: "After on")
            for _ in 0 ..< 60 where sent.withLock({ $0.isEmpty }) {
                await clock.advance(by: .seconds(60))
                try? await wait(until: !sent.withLock { $0.isEmpty }, timeout: .milliseconds(100))
            }
            running.cancel()
            await running.value

            #expect(sent.withLock { $0 } == expected)
        }
    }

    @Test func entriesQueuedWhileThePersonSharedArentSentOnceTheyNoLongerDo() async throws {
        try await withTestContainer {
            let consentChecks = Mutex(0)
            let started = Mutex<RemoteLogDriver?>(nil)
            let polling = MockLogPolling()
            let analytics = MockAnalyticsClient()
            let ingest = MockAxiomIngestService()
            // Granted for the shipper's first check and the driver's hundred, then withdrawn, so the
            // batch the hundredth fills finds it gone before the next check does.
            given(analytics).isGranted.willProduce {
                let check = consentChecks.withLock { checks in
                    checks += 1
                    return checks
                }
                return check <= 101
            }
            given(polling).start(.any).willProduce { driver in
                started.withLock { $0 = driver as? RemoteLogDriver }
            }
            given(polling).stop(.any).willReturn()
            given(ingest).ingest(.any, into: .any).willReturn(DeferredTask {})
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

            let running = Task { await sut.run(configuration) }
            try await wait(until: started.withLock { $0 != nil }, timeout: .seconds(30))
            let driver = try #require(started.withLock { $0 })
            let date = Date()
            for index in 0 ..< 100 {
                driver.process(level: .error, subsystem: "CloudSync", category: "DeviceSync", date: date, message: "Entry \(index)")
            }
            try await wait(until: consentChecks.withLock { $0 } >= 102, timeout: .seconds(30))
            for _ in 0 ..< 3 {
                await clock.advance(by: .seconds(60))
                try? await wait(until: false, timeout: .milliseconds(50))
            }
            running.cancel()
            await running.value

            verify(ingest).ingest(.any, into: .any).called(.never)
        }
    }
}
