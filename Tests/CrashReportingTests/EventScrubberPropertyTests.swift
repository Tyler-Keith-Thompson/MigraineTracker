#if canImport(Sentry)
    @testable import CrashReporting
    import Foundation
    import Generators
    import PropertyBased
    import Sampling
    import Sentry
    import Testing

    extension Tag {
        @Tag static var randomized: Self
    }

    @Suite("CrashReporting: what a report keeps, for any event", .timeLimit(.minutes(1)))
    struct EventScrubberPropertyTests {
        // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator
        // through its platform-stable draws, so a failure replays from the seed in its message: swap
        // `seeds` for `Gen<UInt64>.always(<seed>)`. Draws are append-only: a new field draws last.
        // Each dropped value is a token of its own ("dropped-<n>"), and the event is checked as the
        // SDK sends it, serialized, so a token found anywhere in the JSON survived the scrub.
        @Test("Any event leaves with nothing but its stack, release, app, system and device family", .tags(.randomized))
        func anyEventLeavesWithNothingElse() async {
            let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
            await propertyCheck(count: 200, input: seeds) { seed in
                var generator = Xoshiro256StarStar(seed: seed)
                let drawn = DrawnEvent.draw(using: &generator)

                let actual = EventScrubber.scrub(drawn.event).serialize()

                let data = (try? JSONSerialization.data(withJSONObject: actual, options: [.sortedKeys])) ?? Data()
                let json = String(bytes: data, encoding: .utf8) ?? ""
                #expect(Set(actual.keys).isSubset(of: DrawnEvent.keptKeys), "seed \(seed)")
                for token in drawn.droppedTokens {
                    #expect(!json.contains(token), "seed \(seed): \(token) survived")
                }
                for token in drawn.keptTokens {
                    #expect(json.contains(token), "seed \(seed): \(token) was lost")
                }
                let contexts = actual["contexts"] as? [String: [String: Any]] ?? [:]
                #expect(contexts.allSatisfy { DrawnEvent.keptContexts[$0.key]?.isSuperset(of: $0.value.keys) ?? false }, "seed \(seed)")
                #expect(contexts.keys.sorted() == drawn.expectedContexts, "seed \(seed)")
            }
        }
    }

    /// The tokens one event is drawn with, each kept or dropped, unique within the event.
    private final class Tokens {
        // Each token ends in a dash, so none is a prefix of another ("-1-" isn't in "-12-").
        private let prefix: String
        private var count = 0
        private(set) var dropped: [String] = []
        private(set) var kept: [String] = []

        init(prefix: String) {
            self.prefix = prefix
        }

        /// A new token the scrubbed event should keep.
        func keep() -> String {
            let token = next("kept")
            kept.append(token)
            return token
        }

        /// A new token the scrubbed event should drop.
        func drop() -> String {
            let token = next("dropped")
            dropped.append(token)
            return token
        }

        private func next(_ kind: String) -> String {
            count += 1
            return "\(prefix)-\(kind)-\(count)-"
        }
    }

    /// An event drawn at random, each value it should keep or drop a token of its own.
    private struct DrawnEvent {
        let event: Event
        let droppedTokens: [String]
        let keptTokens: [String]
        /// The contexts the scrubbed event should hold, sorted: those drawn with a kept key.
        let expectedContexts: [String]

        /// Every top-level key a scrubbed event may serialize to, worked out by hand from the list
        /// of what it keeps.
        static let keptKeys: Set<String> = [
            "event_id", "timestamp", "level", "platform", "release", "dist", "environment",
            "exception", "threads", "stacktrace", "debug_meta", "sdk", "type", "contexts"
        ]

        /// The contexts and their keys a report keeps, written out apart from EventScrubber's own.
        static let keptContexts: [String: Set<String>] = [
            "app": ["app_identifier", "app_name", "app_version", "app_build", "build_type"],
            "os": ["name", "version", "build"],
            "device": ["family"]
        ]

        static func draw(using generator: inout Xoshiro256StarStar) -> DrawnEvent {
            let tokens = Tokens(prefix: String(generator.next(), radix: 36))
            let event = Event(level: .error)
            event.releaseName = tokens.keep()
            event.environment = tokens.keep()
            drawPersonal(into: event, tokens: tokens, using: &generator)
            drawDescriptions(into: event, tokens: tokens, using: &generator)
            let expectedContexts = drawContexts(into: event, tokens: tokens, using: &generator)
            drawExceptions(into: event, tokens: tokens, using: &generator)
            drawThreads(into: event, tokens: tokens, using: &generator)
            return DrawnEvent(event: event, droppedTokens: tokens.dropped, keptTokens: tokens.kept, expectedContexts: expectedContexts)
        }

        /// The request, the user and the breadcrumbs, each or none.
        private static func drawPersonal(into event: Event, tokens: Tokens, using generator: inout Xoshiro256StarStar) {
            if generator.bernoulli(0.5) {
                let request = SentryRequest()
                request.url = tokens.drop()
                request.queryString = tokens.drop()
                request.headers = ["Cookie": tokens.drop()]
                event.request = request
            }
            if generator.bernoulli(0.5) {
                let user = User(userId: tokens.drop())
                user.email = tokens.drop()
                user.ipAddress = tokens.drop()
                event.user = user
            }
            if generator.bernoulli(0.5) {
                event.breadcrumbs = (0 ..< generator.integer(in: 1 ... 4)).map { _ in
                    let breadcrumb = Breadcrumb(level: .info, category: tokens.drop())
                    breadcrumb.message = tokens.drop()
                    breadcrumb.setData(value: tokens.drop(), key: "url")
                    return breadcrumb
                }
            }
        }

        /// The extra data, the tags, the message and the rest of what describes the event.
        private static func drawDescriptions(into event: Event, tokens: Tokens, using generator: inout Xoshiro256StarStar) {
            if generator.bernoulli(0.5) {
                event.extra = [tokens.drop(): tokens.drop()]
            }
            if generator.bernoulli(0.5) {
                event.tags = [tokens.drop(): tokens.drop()]
            }
            if generator.bernoulli(0.5) {
                event.message = SentryMessage(formatted: tokens.drop())
            }
            if generator.bernoulli(0.5) {
                event.serverName = tokens.drop()
                event.logger = tokens.drop()
                event.transaction = tokens.drop()
                event.fingerprint = [tokens.drop()]
                event.modules = [tokens.drop(): tokens.drop()]
            }
        }

        /// Kept and other contexts, each with kept and other keys.
        ///
        /// - Returns: The contexts drawn with a kept key, sorted.
        private static func drawContexts(into event: Event, tokens: Tokens, using generator: inout Xoshiro256StarStar) -> [String] {
            var contexts: [String: [String: Any]] = [:]
            var expected: [String] = []
            for name in ["app", "os", "device", "culture", "user info", "trace"] where generator.bernoulli(0.6) {
                var context: [String: Any] = [:]
                for key in keptContexts[name, default: []].sorted() where generator.bernoulli(0.5) {
                    context[key] = tokens.keep()
                }
                if !context.isEmpty {
                    expected.append(name)
                }
                for _ in 0 ..< generator.integer(in: 0 ... 3) {
                    context[tokens.drop()] = tokens.drop()
                }
                // The keys beside a kept one that a report must never carry.
                context[name == "device" ? "model" : "device_app_hash"] = tokens.drop()
                contexts[name] = context
            }
            event.context = contexts.isEmpty ? nil : contexts
            return expected.sorted()
        }

        /// Exceptions whose mechanisms and frames carry what a report drops.
        private static func drawExceptions(into event: Event, tokens: Tokens, using generator: inout Xoshiro256StarStar) {
            guard generator.bernoulli(0.7) else { return }
            event.exceptions = (0 ..< generator.integer(in: 1 ... 3)).map { _ in
                let exception = Exception(value: tokens.keep(), type: tokens.keep())
                let mechanism = Mechanism(type: tokens.keep())
                mechanism.data = ["NSErrorFailingURLStringKey": tokens.drop()]
                mechanism.desc = tokens.drop()
                exception.mechanism = mechanism
                let frame = Frame()
                frame.function = tokens.keep()
                frame.vars = ["latitude": tokens.drop()]
                frame.contextLine = tokens.drop()
                exception.stacktrace = SentryStacktrace(frames: [frame], registers: [:])
                return exception
            }
        }

        /// Threads whose frames carry what a report drops.
        private static func drawThreads(into event: Event, tokens: Tokens, using generator: inout Xoshiro256StarStar) {
            guard generator.bernoulli(0.7) else { return }
            event.threads = (0 ..< generator.integer(in: 1 ... 3)).map { index in
                let thread = SentryThread(threadId: NSNumber(value: index))
                thread.name = tokens.keep()
                let frame = Frame()
                frame.function = tokens.keep()
                frame.vars = ["longitude": tokens.drop()]
                thread.stacktrace = SentryStacktrace(frames: [frame], registers: [:])
                return thread
            }
        }
    }
#endif
