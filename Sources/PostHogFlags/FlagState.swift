import FeatureFlags

/// What a ``PostHogVendor`` holds: its flags, where they stand, and which evaluation may still
/// change them.
struct FlagState: Sendable {
    /// Where the flags stand after the latest evaluation.
    private(set) var status: PostHogVendor.Status = .notLoaded
    /// The flags of the last evaluation that succeeded, by key.
    private(set) var flags: [String: PostHogFlag] = [:]
    /// Counts the times the flags were forgotten, so an evaluation sent before then changes
    /// nothing when it lands after.
    private(set) var generation = 0

    /// The value the vendor answers `key` with.
    ///
    /// - Throws: `VendorError.notReady` before any evaluation, and `VendorError.failed` when every
    ///   one has failed.
    func value(of key: String) throws(VendorError) -> FlagValue? {
        switch status {
        case .notLoaded:
            throw .notReady
        case .failed:
            throw .failed
        case .ready, .stale:
            return flags[key]?.value
        }
    }

    // The flags are empty whenever the status doesn't answer: only an answer fills them, and
    // forgetting empties them with the status.
    /// The payload of `key`, or `nil` when the flag has none or the vendor doesn't answer.
    func payload(of key: String) -> FlagValue? {
        flags[key]?.payload
    }

    /// Takes what an evaluation sent during `generation` came to.
    ///
    /// A failure keeps the flags held, so whether the vendor answers doesn't change and no key's
    /// answer does.
    ///
    /// - Returns: The keys whose answer changed, sorted: each whose flag changed, which is every
    ///   key held once the vendor starts answering, as it held none before. None for an evaluation
    ///   sent before the flags were last forgotten, which changes nothing.
    /// - Throws: The evaluation's failure, once it is recorded in ``status``.
    mutating func record(_ outcome: Outcome, sentIn generation: Int) throws(PostHogVendor.Failure) -> [String] {
        guard generation == self.generation else {
            return []
        }
        switch outcome {
        case .failed(let failure):
            status = status.answers ? .stale(failure) : .failed(failure)
            throw failure
        case .evaluated(let evaluated, let isPartial):
            let previous = flags
            // A partial answer leaves out what PostHog failed to evaluate: those keep what the
            // last answer gave.
            flags = isPartial ? flags.merging(evaluated) { _, new in new } : evaluated
            status = .ready
            return Set(previous.keys).union(flags.keys).filter { previous[$0] != flags[$0] }.sorted()
        }
    }

    /// Forgets every flag, so each reads its default again, and drops any evaluation in flight.
    ///
    /// - Returns: The keys the vendor held, sorted.
    mutating func forget() -> [String] {
        let held = flags.keys.sorted()
        generation += 1
        flags = [:]
        status = .notLoaded
        return held
    }
}

/// What a request for the flags came to.
enum Outcome: Sendable, Equatable {
    /// PostHog's flags, and whether it left some out.
    case evaluated([String: PostHogFlag], isPartial: Bool)
    /// No flags, and why.
    case failed(PostHogVendor.Failure)
}
