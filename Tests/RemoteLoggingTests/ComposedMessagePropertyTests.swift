import Foundation
import Generators
import MigraineTrackerTestSupport
import OSLogClient
import PropertyBased
@testable import RemoteLogging
import Sampling
import Testing

// Property tests: whatever message the system's log composed, `<private>` placeholders and all, the
// body sent carries it exactly as composed, in its message field alone, beside the entry's logger,
// level and time and the context, and nothing else. 1_797_465_600 is 2026-12-17T00:00Z.
@Suite("RemoteLogging: a composed message goes as composed, and nowhere else", .timeLimit(.minutes(1)))
struct ComposedMessagePropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message. Each message is
    // a run of words, values and `<private>` placeholders, each word marked MSG# so finding the
    // marker in another field finds the message there; subsystems and categories are drawn from
    // names that hold no marker.
    @Test("Any composed message reaches the body as composed, in its message alone", .tags(.randomized))
    func anyComposedMessageReachesTheBodyAsComposedInItsMessageAlone() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        let characters = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 .,:-_/@\"\\é😀\n\t")
        let levels: [LogDriver.LogLevel] = [.notice, .error, .fault]
        let categories = ["DeviceSync", "LogSender", "Fill", "Risk"]
        let context = RemoteLogContext(appVersion: "1.0 (42)", osVersion: "iOS 26.2", deviceFamily: "iPhone")
        let expectedKeys: Set<String> = ["_time", "level", "subsystem", "category", "message", "appVersion", "osVersion", "deviceFamily"]
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let start = Date(timeIntervalSince1970: 1_797_465_600)
            let (queued, queue) = AsyncStream.makeStream(of: RemoteLogEntry.self)
            let sut = RemoteLogDriver(subsystems: ["CloudSync"], context: context, isGranted: { true }, minimumLevel: { .notice }, queue: queue)
            sut.startSharing(at: start)
            let logged = (0 ..< generator.integer(in: 1 ... 20)).map { index in
                let parts = (0 ..< generator.integer(in: 1 ... 6)).map { _ in
                    guard !generator.bernoulli(0.3) else { return "<private>" }
                    let length = generator.integer(in: 1 ... 16)
                    return "MSG#" + String((0 ..< length).map { _ in characters[generator.integer(in: 0 ... characters.count - 1)] })
                }
                return (
                    level: levels[generator.integer(in: 0 ... levels.count - 1)],
                    category: categories[generator.integer(in: 0 ... categories.count - 1)],
                    date: start.addingTimeInterval(Double(index) + 0.125),
                    message: parts.joined(separator: " ")
                )
            }

            for entry in logged {
                sut.process(level: entry.level, subsystem: "CloudSync", category: entry.category, date: entry.date, message: entry.message)
            }
            queue.finish()

            var entries: [RemoteLogEntry] = []
            for await entry in queued {
                entries.append(entry)
            }
            let body = (try? JSONEncoder().encode(entries)) ?? Data()
            let objects = (try? JSONSerialization.jsonObject(with: body) as? [[String: String]]) ?? []
            #expect(objects.count == logged.count, "seed \(seed)")
            for (object, entry) in zip(objects, logged) {
                let expectedTime = entry.date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
                #expect(Set(object.keys) == expectedKeys, "seed \(seed)")
                #expect(object["message"] == entry.message, "seed \(seed)")
                #expect(object["_time"] == expectedTime, "seed \(seed)")
                #expect(object["level"] == entry.level.rawValue, "seed \(seed)")
                #expect(object["subsystem"] == "CloudSync", "seed \(seed)")
                #expect(object["category"] == entry.category, "seed \(seed)")
                #expect(object["appVersion"] == context.appVersion, "seed \(seed)")
                #expect(object["osVersion"] == context.osVersion, "seed \(seed)")
                #expect(object["deviceFamily"] == context.deviceFamily, "seed \(seed)")
                #expect(object.filter { $0.key != "message" }.values.allSatisfy { !$0.contains("MSG#") && !$0.contains("<private>") }, "seed \(seed)")
            }
        }
    }
}
