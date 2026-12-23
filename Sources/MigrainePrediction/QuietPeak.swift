import Foundation

// The start of its window kept with it: the morning question needs it to tell whether an entry came
// overnight, and a peak of another night (a later start) replaces it rather than competing with it.
// The hour rounded down, never to the nearest: rounding up could name an hour after the quiet hours,
// or after the morning question itself, and a Yes would log an entry that hasn't started. Never
// before the quiet hours began either, as the question asks about them.
/// The hour a kind's risk stood highest during one night's quiet hours, which the morning question
/// asks about.
public struct QuietPeak: Hashable, Sendable, Codable {
    /// The time asked about: the whole hour on the person's clock the risk was worked out in, or when
    /// the quiet hours began when that is later.
    public let hour: Date
    /// The risk's probability then.
    public let probability: Double
    /// When the quiet hours it fell in began.
    public let quietSince: Date

    /// The peak of `probability` at `hour`, in the quiet hours that began at `quietSince`.
    ///
    /// - Parameters:
    ///   - hour: The time asked about.
    ///   - probability: The risk's probability then.
    ///   - quietSince: When the quiet hours it fell in began.
    public init(hour: Date, probability: Double, quietSince: Date) {
        self.hour = hour
        self.probability = probability
        self.quietSince = quietSince
    }

    // The whole hour is at or before `now`, and the quiet hours hold `now`, so the time is neither
    // after `now` nor after the quiet hours end.
    /// The peak of a risk of `probability` worked out at `now`, in the quiet hours that began at
    /// `quietSince`: asked about at the whole hour of `now` on `calendar`'s clock, or at `quietSince`
    /// when that is later.
    ///
    /// - Parameters:
    ///   - now: When the risk was worked out, in the quiet hours.
    ///   - probability: The risk's probability then.
    ///   - quietSince: When the quiet hours holding `now` began.
    ///   - calendar: The calendar and time zone the person's clock reads in.
    public init(workedOutAt now: Date, probability: Double, quietSince: Date, calendar: Calendar) {
        let wholeHour = calendar.dateInterval(of: .hour, for: now)?.start ?? now
        self.init(hour: max(wholeHour, quietSince), probability: probability, quietSince: quietSince)
    }
}
