import Foundation

/// Where a person's selection on the history's line charts stands: nothing selected, a finger
/// sliding along a chart, or a moment kept after the finger lifted, with the haptic each move into
/// another moment calls for.
///
/// Every change goes through ``applying(_:over:)``. A finger sliding into another moment, or touching
/// down in one other than the moment kept, advances ``pulse`` with that moment's
/// ``PressureMoment/feedback``; nothing else does, so a screen that plays a haptic each time the
/// pulse changes plays none while no finger is down: not when the finger lifts, the selection is
/// cleared, or VoiceOver steps it.
///
/// ```swift
/// var scrub = TimelineScrub()
/// scrub = scrub.applying(.drag(touched), over: moments)  // scrubbing; the pulse advances
/// scrub = scrub.applying(.lift, over: moments)           // held at the same moment
/// ```
public struct TimelineScrub: Hashable, Sendable {
    /// Whether a moment is selected, and whether a finger is on the chart.
    public let phase: Phase
    /// The haptics called for so far.
    public let pulse: Pulse

    /// Nothing selected, and no haptic called for.
    public init() {
        self.init(phase: .idle, pulse: Pulse(count: 0, feedback: nil))
    }

    private init(phase: Phase, pulse: Pulse) {
        self.phase = phase
        self.pulse = pulse
    }

    /// The start of the moment selected, or `nil` when none is.
    public var selected: Date? {
        switch phase {
        case .idle: nil
        case .scrubbing(let start), .held(let start): start
        }
    }

    /// The selection after `action`, over `moments`.
    ///
    /// - Parameters:
    ///   - action: What the person did.
    ///   - moments: The moments the charts show.
    /// - Returns: For ``Action/drag(_:)``, scrubbing the moment holding the date, the pulse advanced
    ///   when that moment isn't the one selected; for ``Action/lift``, the moment scrubbed, held;
    ///   for ``Action/step(_:)``, the moment that many on from the one selected held, or from before
    ///   the first (forward) or after the last (back) with none; for ``Action/clear``, nothing
    ///   selected. Every action but a drag keeps the pulse, and with no moments a drag or a step
    ///   changes nothing.
    /// - Complexity: O(*p* + *m*) for *p* points and *m* migraines in `moments`.
    public func applying(_ action: Action, over moments: PressureMoments) -> TimelineScrub {
        switch action {
        case .drag(let date):
            guard let moment = moments.moment(at: date) else {
                return self
            }
            let start = moment.interval.start
            let pulse = start == selected ? pulse : Pulse(count: pulse.count + 1, feedback: moment.feedback)
            return TimelineScrub(phase: .scrubbing(start), pulse: pulse)
        case .lift:
            guard case .scrubbing(let start) = phase else {
                return self
            }
            return TimelineScrub(phase: .held(start), pulse: pulse)
        case .step(let steps):
            guard let target = target(steps, over: moments), let moment = moments.moment(at: target) else {
                return self
            }
            return TimelineScrub(phase: .held(moment.interval.start), pulse: pulse)
        case .clear:
            return TimelineScrub(phase: .idle, pulse: pulse)
        }
    }

    /// The moment selected, as `moments` holds it now, or `nil` when none is selected or there are
    /// no moments.
    ///
    /// - Parameter moments: The moments the charts show.
    /// - Returns: The moment holding ``selected``.
    public func moment(in moments: PressureMoments) -> PressureMoment? {
        selected.flatMap(moments.moment(at:))
    }

    // From nothing, a step forward lands on the first moment and one back on the last, as a
    // VoiceOver swipe up on a slider starts from its low end; further steps go on from there.
    /// The date `steps` moments on from the one selected, or `nil` for no step or no moments.
    private func target(_ steps: Int, over moments: PressureMoments) -> Date? {
        guard steps != 0, let width = moments.width, let span = moments.span else {
            return nil
        }
        let start = selected ?? (steps > 0 ? span.start - width : span.end)
        return start + Double(steps) * width
    }
}

extension TimelineScrub {
    /// Whether a moment is selected, and whether a finger is on the chart.
    public enum Phase: Hashable, Sendable {
        /// Nothing selected.
        case idle
        /// A finger is on a chart, over the moment that starts at the date.
        case scrubbing(Date)
        /// The moment that starts at the date stays selected with no finger on the chart.
        case held(Date)
    }

    /// What the person did on a chart.
    public enum Action: Hashable, Sendable {
        /// A finger touched down on, or slid to, the date.
        case drag(Date)
        /// The finger lifted.
        case lift
        /// VoiceOver stepped the selection this many moments: forward when positive, back when negative.
        case step(Int)
        /// The person cleared the selection.
        case clear
    }

    /// The haptics a scrub has called for: how many, and the latest one.
    public struct Pulse: Hashable, Sendable {
        /// How many moves into another moment there have been.
        public let count: Int
        /// The latest move's haptic, or `nil` before the first.
        public let feedback: PressureMoment.Feedback?
    }
}
