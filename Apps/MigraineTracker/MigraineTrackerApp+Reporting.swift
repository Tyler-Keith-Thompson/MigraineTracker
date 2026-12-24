import CrashReporting
import DependencyInjection
import FeatureFlags
import os
import PostHogFlags
import RemoteLogging
import UsageAnalytics

extension MigraineTrackerApp {
    /// Starts what the app reports about itself while the person shares how they use it: the remote
    /// flags, the error logs sent to Axiom, the crash reports sent to Sentry and the timings of its
    /// own work, each following `client`'s consent for as long as the app runs.
    ///
    /// - Parameter client: Usage analytics' client, made first, whose consent and identifier each
    ///   of them reads.
    static func startReporting(following client: AnalyticsClient) {
        // Remote flags from the same PostHog project, evaluated only while the person shares how
        // they use the app. Registered before remote logging's shipper is made, as it reads its
        // least severe level from them.
        Self.startFlags()

        // What went wrong, sent to Axiom under the same consent: while the person shares how they
        // use the app, the app's own entries at notice level and above (or the level the remote
        // flag lowers it to), as the system's log composed them. Nothing goes from a build given
        // no token. It runs for as long as the app does, so nothing cancels it.
        let remoteLogging = AppRemoteLogging()
        Task { await remoteLogging.run() }
        // Crash reports go to Sentry only while the person shares how they use the app, the one
        // switch for both: nothing starts before they opt in, and opting out closes the SDK and
        // deletes what it kept. Started this early so a crash in the rest of the launch is caught
        // once they have. It follows the choice for as long as the app runs, so nothing cancels it.
        let crashReporter = Container.crashReporter()
        let consent = client.grantUpdates()
        let crashReporting = Self.crashReportingConfiguration
        Task { await crashReporter.run(crashReporting, following: consent) }

        // How long the app's own work takes and how often it fails, traced and timed under the same
        // consent and token, and sent to Axiom: the tracing and metrics systems bootstrapped here,
        // before the work below starts, and the exporter run for as long as the app runs.
        let telemetry = AppTelemetry()
        telemetry.bootstrap()
        Task { await telemetry.run() }
    }

    /// Registers the feature flags PostHog evaluates as the flags remote logging reads, and runs
    /// their vendor for as long as the app runs.
    ///
    /// Made after usage analytics' client, whose consent and identifier the vendor reads.
    private static func startFlags() {
        do {
            let vendor = try PostHogVendor(projectToken: postHogProjectToken, host: postHogHost)
            let flags = FlagClient(vendor: vendor)
            Container.remoteLoggingFlagClient.register { flags }
            // Runs for as long as the app does, so nothing cancels it.
            Task { await vendor.run() }
        } catch {
            // The token and host are constants, so this is a build's bug: every flag then reads its
            // default.
            logger.error("PostHog's flags vendor couldn't be made: \(String(describing: error), privacy: .public)")
        }
    }
}
