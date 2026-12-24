import Afluent
import AfluentTesting
import Clocks
import DependencyInjection
import FeatureFlags
import Foundation
import Mockable
import OSLogClient
@testable import RemoteLogging
import SharingRecord
import Synchronization
import Testing
import UsageAnalytics

// The remote flag's least severe level: the driver handed entries of every level under a FlagClient
// whose vendor answers the flag, and the real shipper reading the client registered for it.
// 1_797_465_600 is 2026-12-17T00:00Z.
@Suite(.timeLimit(.minutes(1)))
struct RemoteLogLevelTests {
    @Test func aFlagOfInfoLetsInfoEntriesThroughAndKeepsDebugOnTheDevice() async {
        let start = Date(timeIntervalSince1970: 1_797_465_600)
        let context = RemoteLogContext(appVersion: "1.0 (42)", osVersion: "iOS 26.2", deviceFamily: "iPhone")
        let flags = FlagClient(vendor: StaticVendor(["remote-log-level": .string("info")]))
        let (queued, queue) = AsyncStream.makeStream(of: RemoteLogEntry.self)
        let sut = RemoteLogDriver(
            subsystems: ["CloudSync"],
            context: context,
            isGranted: { true },
            minimumLevel: { flags.value(of: .remoteLogLevel) },
            queue: queue
        )
        sut.startSharing(at: start)
        let expected = ["Info", "Notice", "Error", "Fault"]

        sut.process(level: .debug, subsystem: "CloudSync", category: "DeviceSync", date: start.addingTimeInterval(1), message: "Debug")
        sut.process(level: .info, subsystem: "CloudSync", category: "DeviceSync", date: start.addingTimeInterval(2), message: "Info")
        sut.process(level: .notice, subsystem: "CloudSync", category: "DeviceSync", date: start.addingTimeInterval(3), message: "Notice")
        sut.process(level: .error, subsystem: "CloudSync", category: "DeviceSync", date: start.addingTimeInterval(4), message: "Error")
        sut.process(level: .fault, subsystem: "CloudSync", category: "DeviceSync", date: start.addingTimeInterval(5), message: "Fault")
        sut.process(level: .undefined, subsystem: "CloudSync", category: "DeviceSync", date: start.addingTimeInterval(6), message: "Undefined")
        queue.finish()

        var actual: [String] = []
        for await entry in queued {
            actual.append(entry.message)
        }
        #expect(actual == expected)
    }

    @Test(arguments: [
        (RemoteLogLevel.notice, ["Notice", "Error", "Fault"]),
        (.info, ["Info", "Notice", "Error", "Fault"]),
        (.debug, ["Debug", "Info", "Notice", "Error", "Fault"])
    ])
    func noticeErrorAndFaultAreSentAtEveryLevelTheFlagAllows(level: RemoteLogLevel, expected: [String]) async {
        let start = Date(timeIntervalSince1970: 1_797_465_600)
        let context = RemoteLogContext(appVersion: "1.0 (42)", osVersion: "iOS 26.2", deviceFamily: "iPhone")
        let flags = FlagClient(vendor: StaticVendor(["remote-log-level": .string(level.rawValue)]))
        let (queued, queue) = AsyncStream.makeStream(of: RemoteLogEntry.self)
        let sut = RemoteLogDriver(
            subsystems: ["CloudSync"],
            context: context,
            isGranted: { true },
            minimumLevel: { flags.value(of: .remoteLogLevel) },
            queue: queue
        )
        sut.startSharing(at: start)

        sut.process(level: .debug, subsystem: "CloudSync", category: "DeviceSync", date: start.addingTimeInterval(1), message: "Debug")
        sut.process(level: .info, subsystem: "CloudSync", category: "DeviceSync", date: start.addingTimeInterval(2), message: "Info")
        sut.process(level: .notice, subsystem: "CloudSync", category: "DeviceSync", date: start.addingTimeInterval(3), message: "Notice")
        sut.process(level: .error, subsystem: "CloudSync", category: "DeviceSync", date: start.addingTimeInterval(4), message: "Error")
        sut.process(level: .fault, subsystem: "CloudSync", category: "DeviceSync", date: start.addingTimeInterval(5), message: "Fault")
        sut.process(level: .undefined, subsystem: "CloudSync", category: "DeviceSync", date: start.addingTimeInterval(6), message: "Undefined")
        queue.finish()

        var actual: [String] = []
        for await entry in queued {
            actual.append(entry.message)
        }
        #expect(actual == expected)
    }

    @Test func theLevelIsReadAgainForEachEntrySoAChangedFlagTakesEffectAtOnce() async {
        let start = Date(timeIntervalSince1970: 1_797_465_600)
        let context = RemoteLogContext(appVersion: "1.0 (42)", osVersion: "iOS 26.2", deviceFamily: "iPhone")
        let vendor = StaticVendor(["remote-log-level": .string("debug")])
        let flags = FlagClient(vendor: vendor)
        let (queued, queue) = AsyncStream.makeStream(of: RemoteLogEntry.self)
        let sut = RemoteLogDriver(
            subsystems: ["CloudSync"],
            context: context,
            isGranted: { true },
            minimumLevel: { flags.value(of: .remoteLogLevel) },
            queue: queue
        )
        sut.startSharing(at: start)
        let expected = ["Debug while debug"]

        sut.process(level: .debug, subsystem: "CloudSync", category: "DeviceSync", date: start.addingTimeInterval(1), message: "Debug while debug")
        vendor.removeValue(forKey: "remote-log-level")
        sut.process(level: .debug, subsystem: "CloudSync", category: "DeviceSync", date: start.addingTimeInterval(2), message: "Debug at notice")
        queue.finish()

        var actual: [String] = []
        for await entry in queued {
            actual.append(entry.message)
        }
        #expect(actual == expected)
    }

    @Test(arguments: [FlagValue.string("verbose"), .string("Info"), .bool(true), .int(1)])
    func aFlagValueThatIsNoLevelReadsNotice(value: FlagValue) {
        let flags = FlagClient(vendor: StaticVendor(["remote-log-level": value]))
        let expected = RemoteLogLevel.notice

        let actual = flags.value(of: .remoteLogLevel)

        #expect(actual == expected)
    }

    @Test func theShippersDefaultFlagsReadNoticeWithNoVendor() {
        withTestContainer {
            Container.remoteLoggingFlagClient.useProduction()
            let expected = FlagEvaluation(value: RemoteLogLevel.notice, reason: .default)

            let actual = Container.remoteLoggingFlagClient().evaluation(of: .remoteLogLevel)

            #expect(actual == expected)
        }
    }

    @Test func theShipperSendsInfoEntriesWhileTheRegisteredFlagsSayInfo() async throws {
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
            let flags = FlagClient(vendor: StaticVendor(["remote-log-level": .string("info")]))
            Container.logPolling.register { polling }
            Container.analyticsClient.register { analytics }
            Container.axiomIngestService.register { ingest }
            Container.remoteLoggingClock.register { AnyClock(clock) }
            Container.remoteLoggingFlagClient.register { flags }
            Container.sharingRecordStore.useProduction()
            Container.logShipper.useProduction()
            let configuration = LogShippingConfiguration(token: "xaat-0123", dataset: "headfront", subsystems: ["CloudSync"], context: context)
            let sut = Container.logShipper()
            let expected = [["Fetched 3 records", "A pass failed: <private>"]]

            let running = Task { await sut.run(configuration) }
            try await wait(until: started.withLock { $0 != nil }, timeout: .seconds(30))
            let driver = try #require(started.withLock { $0 })
            let date = Date()
            driver.process(level: .debug, subsystem: "CloudSync", category: "DeviceSync", date: date, message: "Asked for 3 records")
            driver.process(level: .info, subsystem: "CloudSync", category: "DeviceSync", date: date, message: "Fetched 3 records")
            driver.process(level: .error, subsystem: "CloudSync", category: "DeviceSync", date: date, message: "A pass failed: <private>")
            for _ in 0 ..< 60 where sent.withLock({ $0.isEmpty }) {
                await clock.advance(by: .seconds(60))
                try? await wait(until: sent.withLock { !$0.isEmpty }, timeout: .milliseconds(100))
            }
            running.cancel()
            await running.value

            #expect(sent.withLock { $0.map { $0.map(\.message) } } == expected)
        }
    }
}
