/// Where the app's traces and metrics go, and what is said of the app and the device with them.
public struct TelemetryExportConfiguration: Sendable, Equatable {
    /// The Axiom API token that may ingest into both datasets; `nil` or blank sends nothing.
    public var token: String?
    /// The Axiom dataset the traces go to, of kind otel:traces:v1.
    public var tracesDataset: String
    /// The Axiom dataset the metrics go to, of kind otel:metrics:v1.
    public var metricsDataset: String
    /// What is said of the app and the device with every span and metric.
    public var resource: TelemetryResource

    /// A configuration of these values.
    ///
    /// - Parameters:
    ///   - token: The Axiom API token; `nil` or blank sends nothing.
    ///   - tracesDataset: The traces' dataset.
    ///   - metricsDataset: The metrics' dataset.
    ///   - resource: What is said of the app and the device.
    public init(token: String?, tracesDataset: String, metricsDataset: String, resource: TelemetryResource) {
        self.token = token
        self.tracesDataset = tracesDataset
        self.metricsDataset = metricsDataset
        self.resource = resource
    }
}
