import DependencyInjection
import Synchronization

// A Mutex rather than an actor: spans end and metrics are recorded from every thread the app runs
// work on, synchronously, as the tracing and metrics APIs call their backends, and each call holds
// the lock for an append or an addition. An actor would make each of them a task of its own.
/// What the app's tracer and metrics factory recorded and the exporter hasn't sent yet, kept only
/// while recording is on.
final class TelemetryRecorder: Sendable {
    /// The most spans, and the most metric points a failed send kept, held at once; past it the
    /// oldest go.
    static let capacity = 1_000

    /// A metric by its label and attributes.
    private struct MetricKey: Hashable {
        let label: String
        let attributes: [TelemetryAttributeValue]
    }

    /// A timer's durations since the last drain.
    private struct Durations {
        var count: UInt64 = 0
        var sum: Int64 = 0
        var min = Int64.max
        var max = Int64.min

        mutating func add(_ nanoseconds: Int64) {
            count += 1
            let (total, overflow) = sum.addingReportingOverflow(nanoseconds)
            sum = overflow ? .max : total
            min = Swift.min(min, nanoseconds)
            max = Swift.max(max, nanoseconds)
        }
    }

    private struct State {
        var isRecording = false
        var spans: [RecordedSpan] = []
        var counters: [MetricKey: Int64] = [:]
        var timers: [MetricKey: Durations] = [:]
        /// When the metrics' current span of time began.
        var windowStart: UInt64 = 0
        /// Points a failed send kept for the next.
        var keptPoints: [MetricPoint] = []
    }

    private let state = Mutex(State())

    init() {}

    /// Whether spans and metrics are recorded now.
    var isRecording: Bool {
        state.withLock { $0.isRecording }
    }

    /// Starts recording, if it wasn't, its metrics' span of time beginning at `now`.
    ///
    /// - Parameter now: Nanoseconds since 1970.
    func start(at now: UInt64) {
        state.withLock { state in
            guard !state.isRecording else { return }
            state.isRecording = true
            state.windowStart = now
        }
    }

    /// Stops recording and drops everything held.
    func stop() {
        state.withLock { $0 = State() }
    }

    /// Keeps `span` while recording; drops it otherwise.
    func record(_ span: RecordedSpan) {
        state.withLock { state in
            guard state.isRecording else { return }
            state.spans.append(span)
            state.spans.removeFirst(Swift.max(0, state.spans.count - Self.capacity))
        }
    }

    /// Adds `amount` to the counter `label` with `attributes` while recording.
    func increment(_ label: String, attributes: [TelemetryAttributeValue], by amount: Int64) {
        state.withLock { state in
            guard state.isRecording else { return }
            let key = MetricKey(label: label, attributes: attributes)
            let (sum, overflow) = state.counters[key, default: 0].addingReportingOverflow(amount)
            state.counters[key] = overflow ? .max : sum
        }
    }

    /// Adds a duration of `nanoseconds` to the timer `label` with `attributes` while recording.
    func record(_ label: String, attributes: [TelemetryAttributeValue], nanoseconds: Int64) {
        state.withLock { state in
            guard state.isRecording else { return }
            state.timers[MetricKey(label: label, attributes: attributes), default: Durations()].add(nanoseconds)
        }
    }

    /// Takes every span held, and every metric's aggregate since the last drain as a point ending at
    /// `now`, after the points a failed send kept; the next span of time begins at `now`.
    ///
    /// - Parameter now: Nanoseconds since 1970.
    /// - Returns: What there is to send, oldest first; nothing while not recording.
    func drain(at now: UInt64) -> TelemetryBatch {
        state.withLock { state in
            guard state.isRecording else { return TelemetryBatch(spans: [], points: []) }
            let start = state.windowStart
            let counts = state.counters.map { key, count in
                MetricPoint(label: key.label, attributes: key.attributes, start: start, end: now, value: .count(count))
            }
            let durations = state.timers.map { key, durations in
                MetricPoint(
                    label: key.label,
                    attributes: key.attributes,
                    start: start,
                    end: now,
                    value: .durations(count: durations.count, sum: durations.sum, min: durations.min, max: durations.max)
                )
            }
            let batch = TelemetryBatch(spans: state.spans, points: state.keptPoints + (counts + durations).sorted(by: MetricPoint.isOrderedBefore))
            state.spans = []
            state.counters = [:]
            state.timers = [:]
            state.keptPoints = []
            state.windowStart = now
            return batch
        }
    }

    /// Keeps `spans`, which failed to go, ahead of those recorded since, while recording.
    func keep(spans: [RecordedSpan]) {
        state.withLock { state in
            guard state.isRecording else { return }
            state.spans = Array((spans + state.spans).suffix(Self.capacity))
        }
    }

    /// Keeps `points`, which failed to go, for the next drain, while recording.
    func keep(points: [MetricPoint]) {
        state.withLock { state in
            guard state.isRecording else { return }
            state.keptPoints = Array((points + state.keptPoints).suffix(Self.capacity))
        }
    }
}

/// What the exporter sends in one round.
struct TelemetryBatch: Equatable, Sendable {
    /// The spans, oldest first.
    let spans: [RecordedSpan]
    /// The metric points, oldest first.
    let points: [MetricPoint]
}

extension MetricPoint {
    // So a batch's points come in one order whatever the dictionary's.
    /// Whether `left` comes before `right`: by label, then attributes.
    fileprivate static func isOrderedBefore(_ left: MetricPoint, _ right: MetricPoint) -> Bool {
        if left.label != right.label {
            return left.label < right.label
        }
        return left.attributes.lexicographicallyPrecedes(right.attributes) { $0.key == $1.key ? $0.value < $1.value : $0.key < $1.key }
    }
}

extension Container {
    // Cached: the tracer, the metrics factory and the exporter share the one recorder.
    /// What the app's tracer and metrics factory recorded, which the exporter sends.
    static let telemetryRecorder = Factory(scope: .cached) { TelemetryRecorder() }
}
