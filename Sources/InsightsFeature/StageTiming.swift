import Clocks
import os

// Timed on the screen's own clock rather than one of its own: tests replace it with one that
// doesn't move, and the logs carry no value a test pins. Signposts for Instruments, an info line
// for the device's log, which `log stream --info` and Console show, with no value of the person's.
// The same few lines are in MigraineRiskService: a module of their own would couple a screen and a
// service that know nothing of each other.
/// Times the stages of a piece of work: an interval signpost around each, and how long it took
/// logged at info.
struct StageTiming: Sendable {
    /// One stage under way: its name, its signpost and when it began.
    struct Stage {
        fileprivate let name: StaticString
        fileprivate let interval: OSSignpostIntervalState
        fileprivate let began: AnyClock<Duration>.Instant
    }

    private let logger: Logger
    private let signposter: OSSignposter
    private let clock: AnyClock<Duration>

    /// Timing under `subsystem` and `category`, by `clock`.
    init(subsystem: String, category: String, clock: AnyClock<Duration>) {
        logger = Logger(subsystem: subsystem, category: category)
        signposter = OSSignposter(subsystem: subsystem, category: category)
        self.clock = clock
    }

    /// Begins the stage `name`.
    func begin(_ name: StaticString) -> Stage {
        Stage(name: name, interval: signposter.beginInterval(name, id: signposter.makeSignpostID()), began: clock.now)
    }

    /// Ends `stage`, logging how long it took.
    func end(_ stage: Stage) {
        signposter.endInterval(stage.name, stage.interval)
        let took = stage.began.duration(to: clock.now)
        let milliseconds = Double(took.components.seconds) * 1_000 + Double(took.components.attoseconds) / 1e15
        logger.info("\(String(describing: stage.name), privacy: .public) took \(milliseconds, format: .fixed(precision: 1), privacy: .public) ms")
    }
}
