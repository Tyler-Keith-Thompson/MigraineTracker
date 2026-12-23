#if canImport(Sentry)
    import DependencyInjection
    import Mockable

    // A seam over SentrySDK's static calls, so the tests pin when the reporter starts, closes and
    // captures without starting the SDK in their process, where its crash handler would catch the
    // test runner's own signals.
    /// Sentry's SDK: the seam over `SentrySDK`.
    @Mockable
    package protocol CrashReportingSDK: Sendable {
        /// Starts the SDK with the options ``CrashReportingConfiguration`` makes, installing its crash
        /// handler and sending what it kept from an earlier launch.
        ///
        /// - Parameter configuration: Where reports go and the build they name.
        func start(_ configuration: CrashReportingConfiguration) async

        /// Closes the SDK: uninstalls its crash handler and sends nothing more, after a last flush of
        /// what it already took.
        func close() async

        /// Sends a non-fatal error whose exception reads `description`.
        ///
        /// - Parameter description: What the error says; the report shows it as its value.
        func captureError(_ description: String) async
    }

    extension Container {
        /// Sentry's SDK, which ``CrashReporter`` starts and closes.
        package static let crashReportingSDK = Factory { _SentrySDK() as CrashReportingSDK }
    }
#endif
