import Foundation

/// When a migraine a person adds at a moment selected on the history's line charts started: a start
/// they can fine-tune, held between the start of the charts' period and now.
///
/// It starts at the moment's start for a moment of an hour or less, which is as fine as a person
/// remembers a start, and at its middle for a longer one, which is the nearest guess to any time in
/// it. That start is rounded down to the minute, so it stays inside the moment, and then held in
/// ``range``. Every later start goes through ``moved(to:)``, which holds it there too.
///
/// ```swift
/// let backdate = BackdatedStart(in: moment.interval, notBefore: period.start, now: clock.now)
/// let later = backdate.moved(to: backdate.start + 600)  // ten minutes on, but never past now
/// let near = later.nearestMigraine(among: logged)       // one logged within an hour, if any
/// ```
public struct BackdatedStart: Hashable, Sendable {
    /// The starts allowed: from the start of the charts' period, or from now when that is later, to
    /// now.
    public let range: ClosedRange<Date>
    /// The start chosen, always in ``range``.
    public let start: Date

    /// The start of a migraine added at `moment`.
    ///
    /// - Parameters:
    ///   - moment: When the moment selected starts and how long it lasts.
    ///   - earliest: The start of the charts' period, before which no migraine is added.
    ///   - now: The time now, after which no migraine is added.
    /// - Returns: A start at the moment's start for a moment of up to ``longestMomentByItsStart``,
    ///   or at its middle for a longer one, rounded down to the minute and held in ``range``.
    public init(in moment: DateInterval, notBefore earliest: Date, now: Date) {
        let suggested = moment.duration <= Self.longestMomentByItsStart
            ? moment.start
            : moment.start + moment.duration / 2
        self.init(range: min(earliest, now) ... now, start: suggested.minuteStart)
    }

    private init(range: ClosedRange<Date>, start: Date) {
        self.range = range
        self.start = start.clamped(to: range)
    }

    /// The same range with the start at `date`, or at the end of the range nearest it when `date`
    /// is outside it.
    ///
    /// - Parameter date: The start the person picked.
    /// - Returns: The start, held in ``range``.
    public func moved(to date: Date) -> BackdatedStart {
        BackdatedStart(range: range, start: date)
    }

    // A witness rather than a flag, since the screen names the time of the one it found.
    /// The start among `migraines` nearest ``start``, when one is within ``nearness`` of it either
    /// way, the earlier of two as near.
    ///
    /// - Parameter migraines: When each migraine already logged started, in any order.
    /// - Returns: The nearest start, or `nil` when none is within ``nearness``.
    /// - Complexity: O(*m*) for *m* migraines.
    public func nearestMigraine(among migraines: [Date]) -> Date? {
        migraines
            .filter(isNear)
            .min { first, second in
                let firstDistance = abs(first.timeIntervalSince(start))
                let secondDistance = abs(second.timeIntervalSince(start))
                return firstDistance == secondDistance ? first < second : firstDistance < secondDistance
            }
    }

    /// Whether `migraine` started within ``nearness`` of the start, either way.
    private func isNear(_ migraine: Date) -> Bool {
        abs(migraine.timeIntervalSince(start)) <= Self.nearness
    }

    /// How close to the start an earlier migraine counts as near it: an hour.
    public static let nearness: TimeInterval = 60 * 60

    /// The longest moment whose start a migraine added there takes, rather than its middle: an hour.
    public static let longestMomentByItsStart: TimeInterval = 60 * 60
}

extension Date {
    /// The start of the minute this date falls in, counted from the reference date, which starts a
    /// minute.
    fileprivate var minuteStart: Date {
        Date(timeIntervalSinceReferenceDate: (timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
    }

    /// This date, or the end of `range` nearest it when it is outside.
    fileprivate func clamped(to range: ClosedRange<Date>) -> Date {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
