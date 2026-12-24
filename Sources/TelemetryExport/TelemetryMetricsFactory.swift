import CoreMetrics
import DependencyInjection

// Counters and timers alone, the two the app's work records (Telemetry's StageMetric); every other
// kind of metric is NOOPMetricsHandler's, kept nowhere.
/// The metrics factory the app bootstraps: each counter's increase and timer's duration is added up
/// in the recorder while recording is on, under only the dimensions ``Telemetry/TelemetryAttribute``
/// lists.
struct TelemetryMetricsFactory: MetricsFactory {
    @ConstructorInjected(Container.telemetryRecorder) private var recorder: TelemetryRecorder

    func makeCounter(label: String, dimensions: [(String, String)]) -> any CounterHandler {
        TelemetryCounter(label: label, attributes: TelemetryAttributeValue.allowed(dimensions), recorder: recorder)
    }

    func makeTimer(label: String, dimensions: [(String, String)]) -> any TimerHandler {
        TelemetryTimer(label: label, attributes: TelemetryAttributeValue.allowed(dimensions), recorder: recorder)
    }

    func makeFloatingPointCounter(label: String, dimensions: [(String, String)]) -> any FloatingPointCounterHandler {
        NOOPMetricsHandler.instance
    }

    func makeMeter(label: String, dimensions: [(String, String)]) -> any MeterHandler {
        NOOPMetricsHandler.instance
    }

    func makeRecorder(label: String, dimensions: [(String, String)], aggregate: Bool) -> any RecorderHandler {
        NOOPMetricsHandler.instance
    }

    func destroyCounter(_ handler: any CounterHandler) {}

    func destroyMeter(_ handler: any MeterHandler) {}

    func destroyFloatingPointCounter(_ handler: any FloatingPointCounterHandler) {}

    func destroyRecorder(_ handler: any RecorderHandler) {}

    func destroyTimer(_ handler: any TimerHandler) {}
}

/// A counter adding up in the recorder.
private final class TelemetryCounter: CounterHandler {
    private let label: String
    private let attributes: [TelemetryAttributeValue]
    private let recorder: TelemetryRecorder

    init(label: String, attributes: [TelemetryAttributeValue], recorder: TelemetryRecorder) {
        self.label = label
        self.attributes = attributes
        self.recorder = recorder
    }

    func increment(by amount: Int64) {
        recorder.increment(label, attributes: attributes, by: amount)
    }

    // A counter's increases are sent as they happen, each span of time's alone, so there is nothing
    // held here to reset.
    func reset() {}
}

/// A timer adding its durations up in the recorder.
private final class TelemetryTimer: TimerHandler {
    private let label: String
    private let attributes: [TelemetryAttributeValue]
    private let recorder: TelemetryRecorder

    init(label: String, attributes: [TelemetryAttributeValue], recorder: TelemetryRecorder) {
        self.label = label
        self.attributes = attributes
        self.recorder = recorder
    }

    func recordNanoseconds(_ duration: Int64) {
        recorder.record(label, attributes: attributes, nanoseconds: duration)
    }
}

extension Container {
    // Cached: the one factory the app bootstraps.
    /// The metrics factory the app bootstraps with `MetricsSystem.bootstrap(_:)` while the build
    /// carries an Axiom token, which keeps its counters and timers for the exporter.
    public static let telemetryMetricsFactory = Factory(scope: .cached) { TelemetryMetricsFactory() as any MetricsFactory }
}
