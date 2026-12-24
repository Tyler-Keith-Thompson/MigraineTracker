import DependencyInjection
import Mockable

// The person's one switch for sharing how they use the app (UsageAnalytics' AnalyticsClient) gates
// it, as it gates the usage events and the log: how long the app's work takes is one more note of
// how it is used, not a choice of its own.
/// Sends how long the app's own work takes and how often it fails to Axiom while the person shares
/// how they use the app.
///
/// The app bootstraps `InstrumentationSystem` with ``Dependencies/Container/telemetryTracer`` and
/// `MetricsSystem` with ``Dependencies/Container/telemetryMetricsFactory``; they record spans,
/// counters and timers only while the exporter runs and the person shares, with only the attribute
/// keys `TelemetryAttribute` lists. Once a minute what they recorded goes to Axiom as OTLP over
/// HTTP, the spans to one dataset and the metrics to another, with the app's version, the system's
/// version and the kind of device. Turning sharing off drops what waits; a send that fails keeps it
/// for the next, at most 1,000 spans and 1,000 metric points. Each request Axiom takes is recorded in
/// `Container.sharingRecordStore` as one item of performance data, its values written as JSON
/// (``SentPerformanceData`` reads one back).
@Mockable
public protocol TelemetryExporter: Sendable {
    /// Records and sends the app's traces and metrics until the task running it is cancelled.
    ///
    /// Returns at once, recording nothing, when `configuration` holds no token or the token or a
    /// dataset can't be sent to Axiom.
    ///
    /// - Parameter configuration: Where the traces and metrics go, and what is said with them.
    func run(_ configuration: TelemetryExportConfiguration) async
}

extension Container {
    // Unique: the exporter keeps nothing between runs but the recorder, which is cached apart.
    /// The exporter the app runs; tests register a `MockTelemetryExporter`, or resolve the real one
    /// over mocked seams.
    public static let telemetryExporter = Factory { _TelemetryExporter() as TelemetryExporter }
}
