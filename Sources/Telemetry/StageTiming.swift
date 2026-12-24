import Clocks
import Metrics
import os
import Tracing

// Timed on the caller's own clock rather than one of its own: tests replace it with one that
// doesn't move, and the logs carry no value a test pins. Signposts for Instruments, an info line
// for the device's log, which `log stream --info` and Console show, and a span and a timer through
// Swift's tracing and metrics APIs, which reach the backend the app bootstrapped, or the one a test
// binds with withTracer and withMetricsFactory, and nothing without one. Each names the stage alone,
// a literal of the code, so nothing of the person's goes with it.
/// Times the stages of a piece of work: an interval signpost, a span and a duration around each, and
/// how long it took logged at info.
public struct StageTiming: Sendable {
    /// One stage under way: its name, its signpost, its span and when it began.
    public struct Stage {
        fileprivate let name: StaticString
        fileprivate let interval: OSSignpostIntervalState
        fileprivate let span: any Span
        fileprivate let began: AnyClock<Duration>.Instant
    }

    private let logger: Logger
    private let signposter: OSSignposter
    private let clock: AnyClock<Duration>

    /// Timing under `subsystem` and `category`, by `clock`.
    ///
    /// - Parameters:
    ///   - subsystem: The subsystem of the log entries and signposts, the module's name.
    ///   - category: Their category, the type's name.
    ///   - clock: The clock each stage's duration is read from.
    public init(subsystem: String, category: String, clock: AnyClock<Duration>) {
        logger = Logger(subsystem: subsystem, category: category)
        signposter = OSSignposter(subsystem: subsystem, category: category)
        self.clock = clock
    }

    // Measuring, never waiting, so no test steers it, and the spans read the system's clock all the
    // same: for work that holds no clock of its own, whose durations then vary in tests.
    /// Timing under `subsystem` and `category`, by the system's continuous clock.
    ///
    /// - Parameters:
    ///   - subsystem: The subsystem of the log entries and signposts, the module's name.
    ///   - category: Their category, the type's name.
    public init(subsystem: String, category: String) {
        self.init(subsystem: subsystem, category: category, clock: AnyClock(ContinuousClock()))
    }

    /// Begins the stage `name`, with a span that is a child of the task's current one.
    ///
    /// - Parameter name: The stage's name, a literal of the code.
    /// - Returns: The stage, for ``end(_:)``.
    public func begin(_ name: StaticString) -> Stage {
        let span = InstrumentationSystem.tracer.startSpan(name.text)
        span.attributes[TelemetryAttribute.stage.rawValue] = name.text
        return Stage(name: name, interval: signposter.beginInterval(name, id: signposter.makeSignpostID()), span: span, began: clock.now)
    }

    /// Ends `stage`, recording and logging how long it took.
    ///
    /// - Parameter stage: A stage ``begin(_:)`` returned, ended once.
    public func end(_ stage: Stage) {
        signposter.endInterval(stage.name, stage.interval)
        stage.span.end()
        let took = stage.began.duration(to: clock.now)
        Timer(label: StageMetric.duration, dimensions: [(TelemetryAttribute.stage.rawValue, stage.name.text)])
            .recordNanoseconds(took.nanoseconds)
        let milliseconds = Double(took.nanoseconds) / 1e6
        logger.info("\(stage.name.text, privacy: .public) took \(milliseconds, format: .fixed(precision: 1), privacy: .public) ms")
    }

    /// Runs `operation` as the stage `name`: its span is the current one while it runs, so the stages
    /// it begins are its children, and says how it ended; a failure other than a cancellation is
    /// counted by its error's case. Whatever ends a task that was cancelled counts as a cancellation.
    ///
    /// - Parameters:
    ///   - name: The stage's name, a literal of the code.
    ///   - isolation: The caller's actor, which `operation` runs on.
    ///   - operation: The stage's work.
    /// - Returns: What `operation` returned.
    /// - Throws: What `operation` threw.
    public func measure<Result>(
        _ name: StaticString,
        isolation: isolated (any Actor)? = #isolation,
        _ operation: () async throws -> Result
    ) async throws -> Result {
        let stage = begin(name)
        defer { end(stage) }
        do {
            let result = try await InstrumentationContext.$current.withValue(stage.span.context) {
                try await operation()
            }
            stage.span.attributes[TelemetryAttribute.outcome.rawValue] = StageOutcome.success.rawValue
            return result
        } catch where error is CancellationError || Task.isCancelled {
            // A cancelled request may end in a transport failure (URLSession's), which isn't one.
            stage.span.attributes[TelemetryAttribute.outcome.rawValue] = StageOutcome.cancelled.rawValue
            throw error
        } catch {
            stage.span.attributes[TelemetryAttribute.outcome.rawValue] = StageOutcome.failure.rawValue
            stage.span.attributes[TelemetryAttribute.errorCase.rawValue] = ErrorCase.name(of: error)
            stage.span.setStatus(SpanStatus(code: .error))
            countFailure(of: name, error)
            throw error
        }
    }

    /// Counts a failure of the stage `name` by its reason's case, for a stage that goes on past it (a
    /// source that failed, whose part is left out) or says it failed without throwing (a sync's
    /// problem); a cancellation, or anything a cancelled task throws, is no failure and isn't counted.
    ///
    /// - Parameters:
    ///   - name: The stage's name, a literal of the code.
    ///   - reason: The error it failed with, or the value that says why it failed (``ErrorCase``).
    public func countFailure(of name: StaticString, _ reason: Any) {
        guard !(reason is CancellationError), !Task.isCancelled else { return }
        Counter(
            label: StageMetric.failures,
            dimensions: [(TelemetryAttribute.stage.rawValue, name.text), (TelemetryAttribute.errorCase.rawValue, ErrorCase.name(of: reason))]
        )
        .increment()
    }
}

extension StaticString {
    /// The literal as a string.
    fileprivate var text: String {
        String(describing: self)
    }
}

extension Duration {
    /// The duration in whole nanoseconds, saturating at the largest a timer takes.
    fileprivate var nanoseconds: Int64 {
        let (seconds, attoseconds) = components
        let (whole, overflow) = seconds.multipliedReportingOverflow(by: 1_000_000_000)
        guard !overflow else { return seconds < 0 ? .min : .max }
        let (total, overflowAgain) = whole.addingReportingOverflow(attoseconds / 1_000_000_000)
        guard !overflowAgain else { return seconds < 0 ? .min : .max }
        return total
    }
}
