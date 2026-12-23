#if canImport(Sentry)
    import Sentry

    // Sentry's own word for it: an SDK's event scrubber removes data before an event leaves.
    // In place rather than a new Event: the SDK keeps flags of its own on the object it hands
    // beforeSend (whether it is a crash, an app hang), which a copy made from the public properties
    // would lose. Every public property is either kept below or cleared, so one the SDK adds later
    // goes out only if it is set by default; EventScrubberTests reads each.
    /// What every crash report is cut down to before it leaves the device: its stack, the release,
    /// the app, the system and the kind of device.
    enum EventScrubber {
        /// The contexts a report keeps, each with the keys it keeps: the app's name and build, the
        /// system's version and the device's family alone (never its model, name or the app's
        /// per-device hash).
        static let keptContexts: [String: Set<String>] = [
            "app": ["app_identifier", "app_name", "app_version", "app_build", "build_type"],
            "os": ["name", "version", "build"],
            "device": ["family"]
        ]

        /// `event`, cut down to what a report may carry.
        ///
        /// It keeps the event's identifier, time, level, platform and type, the release (its name,
        /// distribution and environment), the SDK's name and version, the exceptions, threads and
        /// stack with their frames' addresses, symbols and images, and ``keptContexts``. It drops
        /// the message, the error, the request, the user, the breadcrumbs, every other context, the
        /// extra data, the tags, the modules, the fingerprint, the transaction, the logger, the
        /// server's name, an exception mechanism's data, description and link, and a frame's
        /// variables and source lines.
        ///
        /// - Parameter event: The event the SDK is about to send.
        /// - Returns: The same event, scrubbed.
        static func scrub(_ event: Event) -> Event {
            event.message = nil
            event.error = nil
            event.request = nil
            event.user = nil
            event.breadcrumbs = nil
            event.extra = nil
            event.tags = nil
            event.modules = nil
            event.fingerprint = nil
            event.transaction = nil
            event.logger = nil
            event.serverName = nil
            event.context = event.context?.keeping(keptContexts)
            event.exceptions?.forEach { $0.scrub() }
            event.threads?.forEach { $0.stacktrace?.scrub() }
            event.stacktrace?.scrub()
            return event
        }
    }

    extension [String: [String: Any]] {
        /// The contexts `kept` names, each with only the keys it lists; nil when none is left.
        fileprivate func keeping(_ kept: [String: Set<String>]) -> [String: [String: Any]]? {
            let scrubbed = reduce(into: [String: [String: Any]]()) { contexts, context in
                guard let keys = kept[context.key] else { return }
                let values = context.value.filter { keys.contains($0.key) }
                if !values.isEmpty {
                    contexts[context.key] = values
                }
            }
            return scrubbed.isEmpty ? nil : scrubbed
        }
    }

    extension Exception {
        /// Clears what an exception carries beyond its type, value and stack: its mechanism's data
        /// (an error's user info), description and link, and its frames' variables and source.
        fileprivate func scrub() {
            mechanism?.data = nil
            mechanism?.desc = nil
            mechanism?.helpLink = nil
            stacktrace?.scrub()
        }
    }

    extension SentryStacktrace {
        /// Clears every frame's variables and source lines, keeping its addresses and symbols.
        fileprivate func scrub() {
            for frame in frames {
                frame.vars = nil
                frame.contextLine = nil
                frame.preContext = nil
                frame.postContext = nil
            }
        }
    }
#endif
