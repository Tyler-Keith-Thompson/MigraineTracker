import DependencyInjection
import Foundation
import OSLogClient
import RemoteLogging

// A holder, as AppAnalytics is: made in init() after startAnalytics() registers the analytics
// client, which the shipper resolves for the person's consent.
/// Remote logging's shipper, resolved as the app's init() makes it, and what it is run with.
struct AppRemoteLogging {
    // Each module's loggers take the module's name as their subsystem (AGENTS.md), so these are
    // the modules that log. A module that starts logging adds its name here; RemoteLogging's own
    // entries are never sent, whatever this holds.
    /// The subsystems of the app's own loggers, the only ones whose entries are sent.
    static let subsystems: Set<String> = [
        "AllWeatherChart", "BarometerService", "CalendarService", "CloudSync", "EnvelopeEncryption", "HealthService", "HistoryBackfill",
        "HistoryFeature", "HomeFeature", "Hunches", "InsightsFeature", "KeySharing", "LocationService", "MigraineLog",
        "MigraineLogging", "MigraineRiskService", "MigraineTrackerApp", "OnboardingFeature", "PostHogFlags",
        "PressureHistory", "SampleDataDrawer", "SettingsFeature", "UsageAnalytics", "WatchMovement",
        "WatchTransfer"
    ]

    @ConstructorInjected(Container.logShipper) var shipper: LogShipper

    // OSLogClient's one client is set up here alone, and only with a token, as it traps when used
    // before. Read once a minute, as a read scans the process's whole log, from its start in this
    // process, as the store holds this process alone. A debug build leaves it to the debug drawer's
    // console, which sets it up (every 2 seconds) as it is installed: OSLogClient refuses a second
    // set-up, and whichever of the two came second would go without.
    /// Sets up the reading of the system's log and runs the shipper for as long as the app runs;
    /// does nothing in a build carrying no token.
    func run() async {
        let configuration = configuration
        guard let token = configuration.token, !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }
        #if !DEBUG
            // A store that can't be opened leaves it unset, and the shipper then reads nothing.
            try? await OSLogClient.initialize(pollingInterval: .long, lastProcessedStrategy: .inMemory)
        #endif
        await shipper.run(configuration)
    }

    /// What the shipper runs with: the token and dataset the build put in Info.plist
    /// (remote_logging_infoplist.bzl), no token when the build was given none.
    var configuration: LogShippingConfiguration {
        LogShippingConfiguration(
            token: Bundle.main.object(forInfoDictionaryKey: "HeadfrontAxiomIngestToken") as? String,
            dataset: Bundle.main.object(forInfoDictionaryKey: "HeadfrontAxiomDataset") as? String ?? "headfront-logs",
            subsystems: Self.subsystems,
            context: .current
        )
    }
}
