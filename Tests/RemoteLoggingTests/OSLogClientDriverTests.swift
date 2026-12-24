import Foundation
import os
import OSLogClient
@testable import RemoteLogging
import Testing

// OSLogClient's polling over this test process's own log, on the Mac, through a LogClient of the
// test's own rather than OSLogClient's process-wide one. Each test logs under a subsystem unique to
// the run, so nothing else the process logs is queued, and polls once, at once, rather than on the
// client's interval.
@Suite(.timeLimit(.minutes(1)))
struct OSLogClientDriverTests {
    @Test func anEntryLoggedInTheProcessReachesTheDriverAsTheSystemComposedIt() async throws {
        let subsystem = "RemoteLoggingTests.\(UUID().uuidString)"
        let start = Date().addingTimeInterval(-1)
        let context = RemoteLogContext(appVersion: "1.0 (42)", osVersion: "macOS 26.2", deviceFamily: "Mac")
        let (queued, queue) = AsyncStream.makeStream(of: RemoteLogEntry.self)
        let driver = RemoteLogDriver(subsystems: [subsystem], context: context, isGranted: { true }, minimumLevel: { .notice }, queue: queue)
        driver.startSharing(at: start)
        let sut = LogClient(pollingInterval: .long, lastProcessedStrategy: .inMemory, logStore: try OSLogStore(scope: .currentProcessIdentifier))
        await sut.registerDriver(driver)
        let value = "VALUE-\(UUID().uuidString)"
        let expectedMessage = "Saving \(value) failed after 42 tries"

        Logger(subsystem: subsystem, category: "Probe").error("Saving \(value, privacy: .public) failed after \(42) tries")
        Logger(subsystem: subsystem, category: "Probe").info("Not sent")
        Logger(subsystem: "RemoteLoggingTests.\(UUID().uuidString)", category: "Probe").error("Another subsystem")
        await sut.pollImmediately(from: start)
        queue.finish()

        var actual: [RemoteLogEntry] = []
        for await entry in queued {
            actual.append(entry)
        }
        let entry = try #require(actual.first)
        #expect(actual.count == 1)
        #expect(entry.message == expectedMessage)
        #expect(entry.subsystem == subsystem)
        #expect(entry.category == "Probe")
        #expect(entry.level == .error)
        #expect(entry.time >= start)
    }

    @Test func aValueNotLoggedAsPublicReachesTheDriverAsPrivate() async throws {
        let subsystem = "RemoteLoggingTests.\(UUID().uuidString)"
        let start = Date().addingTimeInterval(-1)
        let context = RemoteLogContext(appVersion: "1.0 (42)", osVersion: "macOS 26.2", deviceFamily: "Mac")
        let (queued, queue) = AsyncStream.makeStream(of: RemoteLogEntry.self)
        let driver = RemoteLogDriver(subsystems: [subsystem], context: context, isGranted: { true }, minimumLevel: { .notice }, queue: queue)
        driver.startSharing(at: start)
        let sut = LogClient(pollingInterval: .long, lastProcessedStrategy: .inMemory, logStore: try OSLogStore(scope: .currentProcessIdentifier))
        await sut.registerDriver(driver)
        let secret = "SECRET-\(UUID().uuidString)"
        let expected = ["No key for <private>"]

        Logger(subsystem: subsystem, category: "Probe").error("No key for \(secret)")
        await sut.pollImmediately(from: start)
        queue.finish()

        var actual: [String] = []
        for await entry in queued {
            actual.append(entry.message)
        }
        #expect(actual == expected)
    }
}
