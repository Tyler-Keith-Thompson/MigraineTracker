#if canImport(Sentry)
    import DependencyInjection
    import Mockable

    /// Crash reports, sent to Sentry only while the person agrees to share how they use the app.
    ///
    /// Nothing is started before they agree: no crash handler is installed and nothing is written.
    /// The moment they stop agreeing, the SDK closes and every report it kept on the device is
    /// deleted, so a crash from before they agreed, or after they stopped, is never sent. Each report
    /// leaves cut down to its stack, the app's release, the system's version and the kind of device.
    @Mockable
    public protocol CrashReporter: Sendable {
        /// Starts and stops crash reporting as the person's choice changes, for as long as `consent`
        /// goes on.
        ///
        /// Each `true` starts the SDK unless it is running; each `false` closes it if it is, then
        /// deletes ``CrashReportingConfiguration/cacheDirectory``, whatever it held, the first
        /// `false` too, so reports kept by an earlier launch the person has since opted out of go
        /// with it. Returns when `consent` ends, leaving the SDK as it last stood.
        ///
        /// - Parameters:
        ///   - configuration: Where reports go and the build they name.
        ///   - consent: Whether the person agrees, now and at each change: the first value first.
        func run(_ configuration: CrashReportingConfiguration, following consent: AsyncStream<Bool>) async

        /// Sends a non-fatal error whose exception reads `description`, to check that reports reach
        /// Sentry.
        ///
        /// - Parameter description: What the error says.
        /// - Throws: ``CrashReportingStopped`` when crash reporting isn't running.
        func sendTestError(_ description: String) async throws(CrashReportingStopped)
    }

    extension Container {
        // Cached: one SDK in the process, and one record of whether it is running.
        /// The app's crash reporter, which the app runs once over the person's choice to share usage.
        public static let crashReporter = Factory(scope: .cached) { _CrashReporter() as CrashReporter }
    }
#endif
