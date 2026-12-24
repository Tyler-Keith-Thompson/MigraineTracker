import DependencyInjection
import Tracing

// The context of a span is never put on a request or read from one (inject and extract do nothing):
// no trace leaves the app but through the exporter, so a request to the weather source or PostHog
// carries no trace header.
/// The tracer the app bootstraps: each span that ends while recording is on is kept in the recorder,
/// with only the attributes ``Telemetry/TelemetryAttribute`` lists; every other span records
/// nothing.
struct TelemetryTracer: Tracer {
    @ConstructorInjected(Container.telemetryRecorder) private var recorder: TelemetryRecorder

    func startSpan<Instant: TracerInstant>(
        _ operationName: String,
        context: @autoclosure () -> InstrumentationContext,
        ofKind kind: SpanKind,
        at instant: @autoclosure () -> Instant,
        function: String = #function,
        file fileID: String = #fileID,
        line: UInt = #line
    ) -> TelemetrySpan {
        let parent = context()
        let parentIdentity = parent.telemetrySpanIdentity
        let identity = TelemetrySpanIdentity(
            traceID: parentIdentity?.traceID ?? .randomBytes(count: 16),
            spanID: .randomBytes(count: 8)
        )
        var spanContext = parent
        spanContext.telemetrySpanIdentity = identity
        return TelemetrySpan(
            operationName: operationName,
            context: spanContext,
            identity: identity,
            parentSpanID: parentIdentity?.spanID,
            start: instant().nanosecondsSinceEpoch,
            recorder: recorder.isRecording ? recorder : nil
        )
    }

    func forceFlush() {}

    func inject<Carrier, Inject>(_ context: InstrumentationContext, into carrier: inout Carrier, using injector: Inject)
    where Inject: Injector, Inject.Carrier == Carrier {}

    func extract<Carrier, Extract>(_ carrier: Carrier, into context: inout InstrumentationContext, using extractor: Extract)
    where Extract: Extractor, Extract.Carrier == Carrier {}
}

/// The identifiers of a span, carried in its context so its children join its trace.
struct TelemetrySpanIdentity: Sendable {
    /// The trace's 16 bytes.
    let traceID: [UInt8]
    /// The span's 8 bytes.
    let spanID: [UInt8]
}

extension InstrumentationContext {
    /// The identifiers of the span this context is for, if the app's tracer started one.
    fileprivate(set) var telemetrySpanIdentity: TelemetrySpanIdentity? {
        get { self[TelemetrySpanIdentityKey.self] }
        set { self[TelemetrySpanIdentityKey.self] = newValue }
    }
}

/// The key a span's identifiers are kept under in its context.
private enum TelemetrySpanIdentityKey: InstrumentationContextKey {
    typealias Value = TelemetrySpanIdentity
}

extension [UInt8] {
    /// `count` bytes from the system's random number generator.
    fileprivate static func randomBytes(count: Int) -> [UInt8] {
        var generator = SystemRandomNumberGenerator()
        return (0 ..< count).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
    }
}

extension Container {
    // Cached: the one tracer the app bootstraps.
    /// The tracer the app bootstraps with `InstrumentationSystem.bootstrap(_:)` while the build carries
    /// an Axiom token, which keeps its spans for the exporter.
    public static let telemetryTracer = Factory(scope: .cached) { TelemetryTracer() as any Tracer }
}
