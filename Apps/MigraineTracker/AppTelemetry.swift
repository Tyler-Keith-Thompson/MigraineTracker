import CoreMetrics
import DependencyInjection
import Foundation
import RemoteLogging
import TelemetryExport
import Tracing

// A holder, as AppRemoteLogging is: made in init() after startAnalytics() registers the analytics
// client, which the exporter resolves for the person's consent.
/// The traces and metrics of the app's own work: the tracer and metrics factory the app bootstraps,
/// and the exporter that sends what they record to Axiom.
struct AppTelemetry {
    @ConstructorInjected(Container.telemetryExporter) var exporter: TelemetryExporter
    @ConstructorInjected(Container.telemetryTracer) var tracer: any Tracer
    @ConstructorInjected(Container.telemetryMetricsFactory) var metricsFactory: any MetricsFactory

    // Once a process, here alone: both systems trap on a second bootstrap. A build with no token
    // leaves both as they start, recording nothing; with one, they record only while the exporter
    // runs and the person shares.
    /// Bootstraps `InstrumentationSystem` and `MetricsSystem` with the exporter's tracer and metrics
    /// factory, in a build carrying a token.
    func bootstrap() {
        guard configuration.hasToken else { return }
        InstrumentationSystem.bootstrap(tracer)
        MetricsSystem.bootstrap(metricsFactory)
    }

    /// Runs the exporter for as long as the app runs; does nothing in a build carrying no token.
    func run() async {
        let configuration = configuration
        guard configuration.hasToken else { return }
        await exporter.run(configuration)
    }

    /// What the exporter runs with: the token and datasets the build put in Info.plist
    /// (remote_logging_infoplist.bzl), no token when the build was given none, and what remote
    /// logging says of the app and the device.
    var configuration: TelemetryExportConfiguration {
        let context = RemoteLogContext.current
        return TelemetryExportConfiguration(
            token: Bundle.main.object(forInfoDictionaryKey: "HeadfrontAxiomIngestToken") as? String,
            tracesDataset: Bundle.main.object(forInfoDictionaryKey: "HeadfrontAxiomTracesDataset") as? String ?? "headfront-traces",
            metricsDataset: Bundle.main.object(forInfoDictionaryKey: "HeadfrontAxiomMetricsDataset") as? String ?? "headfront-metrics",
            resource: TelemetryResource(appVersion: context.appVersion, osVersion: context.osVersion, deviceFamily: context.deviceFamily)
        )
    }
}

extension TelemetryExportConfiguration {
    /// Whether the configuration holds a token that isn't blank.
    fileprivate var hasToken: Bool {
        token?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
    }
}
