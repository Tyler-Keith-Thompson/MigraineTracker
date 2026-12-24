import Synchronization
import Telemetry
import Tracing

// A class: a span is shared by reference between the code that started it and the context it lends
// its children, and changes until it ends. A Mutex, as every call on it is short and synchronous.
/// A span of the app's tracer: kept in the recorder as it ends, if recording was on as it began.
final class TelemetrySpan: Span {
    private struct State {
        var operationName: String
        var attributes = SpanAttributes()
        var status = RecordedSpan.Status.unset
        var hasEnded = false
    }

    let context: InstrumentationContext
    private let identity: TelemetrySpanIdentity
    private let parentSpanID: [UInt8]?
    private let start: UInt64
    private let recorder: TelemetryRecorder?
    private let state: Mutex<State>

    /// A span named `operationName`, begun at `start` (nanoseconds since 1970), kept in `recorder` as
    /// it ends, or kept nowhere when it is `nil`.
    init(
        operationName: String,
        context: InstrumentationContext,
        identity: TelemetrySpanIdentity,
        parentSpanID: [UInt8]?,
        start: UInt64,
        recorder: TelemetryRecorder?
    ) {
        self.context = context
        self.identity = identity
        self.parentSpanID = parentSpanID
        self.start = start
        self.recorder = recorder
        state = Mutex(State(operationName: operationName))
    }

    var operationName: String {
        get { state.withLock { $0.operationName } }
        set { state.withLock { $0.operationName = newValue } }
    }

    var attributes: SpanAttributes {
        get { state.withLock { $0.attributes } }
        set { state.withLock { $0.attributes = newValue } }
    }

    var isRecording: Bool {
        recorder != nil && !state.withLock { $0.hasEnded }
    }

    // The status's code alone: its message could hold anything.
    func setStatus(_ status: SpanStatus) {
        state.withLock { $0.status = status.code == .error ? .error : .ok }
    }

    // Events, errors and links aren't sent: an event's name or an error's description could carry a
    // value of the person's, and a link names spans of other traces.
    func addEvent(_ event: SpanEvent) {}

    func recordError<Instant: TracerInstant>(_ error: any Error, attributes: SpanAttributes, at instant: @autoclosure () -> Instant) {}

    func addLink(_ link: SpanLink) {}

    func end<Instant: TracerInstant>(at instant: @autoclosure () -> Instant) {
        let ended = state.withLock { state -> State? in
            guard !state.hasEnded else { return nil }
            state.hasEnded = true
            return state
        }
        guard let ended, let recorder else { return }
        var pairs: [(String, String)] = []
        ended.attributes.forEach { key, value in
            if case .string(let text) = value {
                pairs.append((key, text))
            }
        }
        recorder.record(
            RecordedSpan(
                name: ended.operationName,
                traceID: identity.traceID,
                spanID: identity.spanID,
                parentSpanID: parentSpanID,
                start: start,
                end: instant().nanosecondsSinceEpoch,
                attributes: TelemetryAttributeValue.allowed(pairs),
                status: ended.status
            )
        )
    }
}
