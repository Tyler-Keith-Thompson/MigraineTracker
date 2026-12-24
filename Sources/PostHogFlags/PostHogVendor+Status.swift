extension PostHogVendor {
    /// Where the vendor's flags stand after its latest evaluation.
    public enum Status: Hashable, Sendable {
        /// Nothing evaluated since the vendor was made or the person stopped sharing: resolving
        /// throws `VendorError.notReady`, so every flag reads its default.
        case notLoaded
        /// The latest evaluation got PostHog's flags.
        case ready
        /// The latest evaluation failed and none succeeded before it: resolving throws
        /// `VendorError.failed`, so every flag reads its default.
        case failed(Failure)
        /// The latest evaluation failed, and the vendor answers with the flags of the last one that
        /// succeeded.
        case stale(Failure)
    }
}

extension PostHogVendor.Status {
    /// Whether the vendor answers from flags it holds, rather than throwing `VendorError`.
    var answers: Bool {
        switch self {
        case .notLoaded, .failed: false
        case .ready, .stale: true
        }
    }
}
