import FeatureFlags
import Foundation

/// The parts of PostHog's answer to `POST /flags?v=2` the vendor reads.
///
/// ```json
/// {
///   "flags": {
///     "remote-log-level": {
///       "key": "remote-log-level", "enabled": true, "variant": "info",
///       "metadata": {"payload": "{\"minutes\":30}"}
///     }
///   },
///   "errorsWhileComputingFlags": false,
///   "quotaLimited": []
/// }
/// ```
struct FlagsResponse: Decodable, Sendable {
    /// Each flag PostHog evaluated, by key.
    let flags: [String: Flag]
    /// Whether PostHog failed to evaluate some flags, which it leaves out or marks failed.
    let errorsWhileComputingFlags: Bool?
    /// The products whose quota the project has used, `feature_flags` among them once it can't
    /// evaluate flags.
    let quotaLimited: [String]?

    /// One flag as PostHog evaluated it.
    struct Flag: Decodable, Sendable {
        /// Whether the flag is on for the person.
        let enabled: Bool
        /// The variant's key, for a multivariate flag that is on.
        let variant: String?
        /// Whether PostHog failed to evaluate it.
        let failed: Bool?
        /// What PostHog says of it, its payload among the rest.
        let metadata: Metadata?
    }

    /// What PostHog says of a flag beside its value.
    struct Metadata: Decodable, Sendable {
        /// The flag's payload for the person's value, as PostHog's settings hold it.
        let payload: FlagValue?
    }
}

extension FlagsResponse {
    /// Whether the project's flag requests are used up, so the flags say nothing.
    var isQuotaLimited: Bool {
        quotaLimited?.contains("feature_flags") == true
    }

    /// Whether PostHog left out or failed some flags, so the vendor keeps what it held of those.
    var isPartial: Bool {
        errorsWhileComputingFlags == true
    }

    /// Every flag PostHog evaluated, each as the vendor answers it, by key; those it failed left
    /// out.
    var evaluated: [String: PostHogFlag] {
        flags.filter { $0.value.failed != true }.mapValues(PostHogFlag.init)
    }
}

extension PostHogFlag {
    /// The flag as PostHog evaluated it: a multivariate flag that is on as its variant's key, any
    /// other flag as whether it is on, and its payload read as JSON.
    fileprivate init(_ flag: FlagsResponse.Flag) {
        self.init(
            value: flag.variant.map(FlagValue.string) ?? .bool(flag.enabled),
            payload: flag.metadata?.payload.flatMap(\.parsedPayload)
        )
    }
}

extension FlagValue {
    // PostHog keeps a payload as JSON written into a string; an older answer, or one a proxy
    // rewrote, can carry it as JSON itself. Text that isn't JSON is a payload of that text.
    /// The payload this value of `metadata.payload` holds: the JSON a string holds (none for a
    /// string of JSON's null), the string itself when it holds none, and any other value as it is.
    /// JSON's null itself never gets here, as it decodes as no payload.
    fileprivate var parsedPayload: FlagValue? {
        guard case .string(let text) = self else {
            return self
        }
        guard let parsed = try? JSONDecoder().decode(FlagValue.self, from: Data(text.utf8)) else {
            return self
        }
        return parsed == .null ? nil : parsed
    }
}
