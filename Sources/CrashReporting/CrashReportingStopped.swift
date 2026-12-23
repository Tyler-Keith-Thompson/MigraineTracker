#if canImport(Sentry)
    /// Crash reporting isn't running: the person hasn't opted in, or ``CrashReporter/run(_:following:)``
    /// hasn't started.
    public struct CrashReportingStopped: Error, Sendable, Hashable {
        /// The error.
        public init() {}
    }
#endif
