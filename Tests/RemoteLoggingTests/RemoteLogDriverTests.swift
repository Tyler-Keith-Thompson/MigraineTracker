import Foundation
import OSLogClient
@testable import RemoteLogging
import Synchronization
import Testing

// The driver alone, handed entries as OSLogClient hands them, through its processing method; what
// it queues is read once the queue is finished. 1_797_465_600 is 2026-12-17T00:00Z.
@Suite(.timeLimit(.minutes(1)))
struct RemoteLogDriverTests {
    @Test func onlyEntriesAtNoticeAndAboveFromTheAppsSubsystemsAreQueued() async {
        let start = Date(timeIntervalSince1970: 1_797_465_600)
        let context = RemoteLogContext(appVersion: "1.0 (42)", osVersion: "iOS 26.2", deviceFamily: "iPhone")
        let (queued, queue) = AsyncStream.makeStream(of: RemoteLogEntry.self)
        let sut = RemoteLogDriver(
            subsystems: ["CloudSync", "RemoteLogging"],
            context: context,
            isGranted: { true },
            minimumLevel: { .notice },
            queue: queue
        )
        sut.startSharing(at: start)
        let expected = [
            RemoteLogEntry(
                date: start.addingTimeInterval(3),
                level: .notice,
                subsystem: "CloudSync",
                category: "DeviceSync",
                message: "Notice",
                context: context
            ),
            RemoteLogEntry(
                date: start.addingTimeInterval(4),
                level: .error,
                subsystem: "CloudSync",
                category: "DeviceSync",
                message: "Error",
                context: context
            ),
            RemoteLogEntry(
                date: start.addingTimeInterval(5),
                level: .fault,
                subsystem: "CloudSync",
                category: "DeviceSync",
                message: "Fault",
                context: context
            )
        ]

        sut.process(level: .debug, subsystem: "CloudSync", category: "DeviceSync", date: start.addingTimeInterval(1), message: "Debug")
        sut.process(level: .info, subsystem: "CloudSync", category: "DeviceSync", date: start.addingTimeInterval(2), message: "Info")
        sut.process(level: .notice, subsystem: "CloudSync", category: "DeviceSync", date: start.addingTimeInterval(3), message: "Notice")
        sut.process(level: .error, subsystem: "CloudSync", category: "DeviceSync", date: start.addingTimeInterval(4), message: "Error")
        sut.process(level: .fault, subsystem: "CloudSync", category: "DeviceSync", date: start.addingTimeInterval(5), message: "Fault")
        sut.process(level: .undefined, subsystem: "CloudSync", category: "DeviceSync", date: start.addingTimeInterval(6), message: "Undefined")
        sut.process(level: .error, subsystem: "com.apple.network", category: "connection", date: start.addingTimeInterval(7), message: "System")
        sut.process(level: .error, subsystem: "RemoteLogging", category: "LogSender", date: start.addingTimeInterval(8), message: "Itself")
        queue.finish()

        var actual: [RemoteLogEntry] = []
        for await entry in queued {
            actual.append(entry)
        }
        #expect(actual == expected)
    }

    // "OnDevice" spelled out rather than read from the driver, as the modules that log spell it so.
    @Test func noEntryOfTheOnDeviceCategoryIsQueuedAtAnyLevelWhileTheSubsystemsOtherCategoriesAre() async {
        let start = Date(timeIntervalSince1970: 1_797_465_600)
        let context = RemoteLogContext(appVersion: "1.0 (42)", osVersion: "iOS 26.2", deviceFamily: "iPhone")
        let (queued, queue) = AsyncStream.makeStream(of: RemoteLogEntry.self)
        let sut = RemoteLogDriver(
            subsystems: ["MigraineRiskService"],
            context: context,
            isGranted: { true },
            minimumLevel: { .debug },
            queue: queue
        )
        sut.startSharing(at: start)
        let expected = ["Debug elsewhere", "Fault elsewhere"]

        for (offset, level) in [LogDriver.LogLevel.debug, .info, .notice, .error, .fault].enumerated() {
            sut.process(
                level: level,
                subsystem: "MigraineRiskService",
                category: "OnDevice",
                date: start.addingTimeInterval(Double(offset)),
                message: "On the device"
            )
        }
        sut.process(
            level: .debug,
            subsystem: "MigraineRiskService",
            category: "RiskQuestionAnswerHandler",
            date: start.addingTimeInterval(5),
            message: "Debug elsewhere"
        )
        sut.process(
            level: .fault,
            subsystem: "MigraineRiskService",
            category: "RiskQuestionAnswerHandler",
            date: start.addingTimeInterval(6),
            message: "Fault elsewhere"
        )
        queue.finish()

        var actual: [String] = []
        for await entry in queued {
            actual.append(entry.message)
        }
        #expect(actual == expected)
    }

    @Test func entriesLoggedBeforeSharingStartedArentQueuedAndThoseFromItsMomentAre() async {
        let start = Date(timeIntervalSince1970: 1_797_465_600)
        let context = RemoteLogContext(appVersion: "1.0 (42)", osVersion: "iOS 26.2", deviceFamily: "iPhone")
        let (queued, queue) = AsyncStream.makeStream(of: RemoteLogEntry.self)
        let sut = RemoteLogDriver(subsystems: ["CloudSync"], context: context, isGranted: { true }, minimumLevel: { .notice }, queue: queue)
        sut.startSharing(at: start)
        let expected = ["At the start", "After the start"]

        sut.process(
            level: .error,
            subsystem: "CloudSync",
            category: "DeviceSync",
            date: start.addingTimeInterval(-0.001),
            message: "Before the start"
        )
        sut.process(level: .error, subsystem: "CloudSync", category: "DeviceSync", date: start, message: "At the start")
        sut.process(level: .error, subsystem: "CloudSync", category: "DeviceSync", date: start.addingTimeInterval(1), message: "After the start")
        queue.finish()

        var actual: [String] = []
        for await entry in queued {
            actual.append(entry.message)
        }
        #expect(actual == expected)
    }

    @Test func nothingIsQueuedBeforeSharingStartsOrOnceItStops() async {
        let start = Date(timeIntervalSince1970: 1_797_465_600)
        let context = RemoteLogContext(appVersion: "1.0 (42)", osVersion: "iOS 26.2", deviceFamily: "iPhone")
        let (queued, queue) = AsyncStream.makeStream(of: RemoteLogEntry.self)
        let sut = RemoteLogDriver(subsystems: ["CloudSync"], context: context, isGranted: { true }, minimumLevel: { .notice }, queue: queue)
        let expected = ["While sharing"]

        sut.process(level: .error, subsystem: "CloudSync", category: "DeviceSync", date: start.addingTimeInterval(1), message: "Before sharing")
        sut.startSharing(at: start)
        sut.process(level: .error, subsystem: "CloudSync", category: "DeviceSync", date: start.addingTimeInterval(2), message: "While sharing")
        sut.stopSharing()
        sut.process(level: .error, subsystem: "CloudSync", category: "DeviceSync", date: start.addingTimeInterval(3), message: "After sharing")
        queue.finish()

        var actual: [String] = []
        for await entry in queued {
            actual.append(entry.message)
        }
        #expect(actual == expected)
    }

    @Test func theConsentIsAskedForEachEntryAndNoneIsQueuedWhileThePersonDoesntShare() async {
        let start = Date(timeIntervalSince1970: 1_797_465_600)
        let context = RemoteLogContext(appVersion: "1.0 (42)", osVersion: "iOS 26.2", deviceFamily: "iPhone")
        let granted = Mutex(true)
        let (queued, queue) = AsyncStream.makeStream(of: RemoteLogEntry.self)
        let sut = RemoteLogDriver(
            subsystems: ["CloudSync"],
            context: context,
            isGranted: { granted.withLock { $0 } },
            minimumLevel: { .notice },
            queue: queue
        )
        sut.startSharing(at: start)
        let expected = ["Shared", "Shared again"]

        sut.process(level: .error, subsystem: "CloudSync", category: "DeviceSync", date: start.addingTimeInterval(1), message: "Shared")
        granted.withLock { $0 = false }
        sut.process(level: .error, subsystem: "CloudSync", category: "DeviceSync", date: start.addingTimeInterval(2), message: "Not shared")
        granted.withLock { $0 = true }
        sut.process(level: .error, subsystem: "CloudSync", category: "DeviceSync", date: start.addingTimeInterval(3), message: "Shared again")
        queue.finish()

        var actual: [String] = []
        for await entry in queued {
            actual.append(entry.message)
        }
        #expect(actual == expected)
    }

    @Test func anEntryIsQueuedWithItsComposedMessageLoggerLevelTimeAndTheContext() async {
        let start = Date(timeIntervalSince1970: 1_797_465_600)
        let context = RemoteLogContext(appVersion: "1.0 (42)", osVersion: "iOS 26.2", deviceFamily: "iPhone")
        let (queued, queue) = AsyncStream.makeStream(of: RemoteLogEntry.self)
        let sut = RemoteLogDriver(subsystems: ["CloudSync"], context: context, isGranted: { true }, minimumLevel: { .notice }, queue: queue)
        sut.startSharing(at: start)
        let expected = [
            RemoteLogEntry(
                date: start.addingTimeInterval(1.5),
                level: .fault,
                subsystem: "CloudSync",
                category: "DeviceSync",
                message: "A pass failed after 3 tries: <private>",
                context: context
            )
        ]

        sut.process(
            level: .fault,
            subsystem: "CloudSync",
            category: "DeviceSync",
            date: start.addingTimeInterval(1.5),
            message: "A pass failed after 3 tries: <private>"
        )
        queue.finish()

        var actual: [RemoteLogEntry] = []
        for await entry in queued {
            actual.append(entry)
        }
        #expect(actual == expected)
    }

    @Test func theDriverAsksOSLogClientForTheAppsSubsystemsAloneLessItsOwn() {
        let context = RemoteLogContext(appVersion: "1.0 (42)", osVersion: "iOS 26.2", deviceFamily: "iPhone")
        let (_, queue) = AsyncStream.makeStream(of: RemoteLogEntry.self)
        let expected: Set<LogFilter> = [.subsystem("CloudSync"), .subsystem("HomeFeature")]

        let sut = RemoteLogDriver(
            subsystems: ["CloudSync", "HomeFeature", "RemoteLogging"],
            context: context,
            isGranted: { true },
            minimumLevel: { .notice },
            queue: queue
        )

        #expect(sut.logFilters == expected)
        #expect(sut.id == "RemoteLogging")
    }
}
