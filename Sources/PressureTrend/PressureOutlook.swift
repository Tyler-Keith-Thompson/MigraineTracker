import BarometerService
import Foundation

/// What the weather source's forecast says the sea-level pressure does over the next day: the
/// largest change from the newest weather reading, rising or falling, with the hour it peaks or
/// bottoms out, or that it stays steady.
///
/// Only the forecast's readings (``/BarometerService/PressureSource/forecast``) count, and only
/// those taken after both the newest reading and now, and no more than twenty-four hours after the
/// later of the two, so an hour already past is never the change. Of those, the
/// hour furthest from the newest reading's pressure, either way, is the change; between hours
/// equally far, the earlier. A change of less than 2 hectopascals (about 0.06 inHg) either way is steady, which the
/// forecast can say only when it reaches the last hour of the day. Readings taken at the same moment
/// count as one, whose pressure is their median, and a reading another supersedes doesn't count.
///
/// ```swift
/// let outlook = PressureOutlook(from: newestWeather, now: now, forecast: forecast.readings)
/// // outlook == .falling(Change(size: 6.8 hPa, time: tomorrow at 6 PM))
/// ```
public enum PressureOutlook: Hashable, Sendable {
    /// The pressure rises to its highest by the change's time.
    case rising(Change)
    /// The pressure falls to its lowest by the change's time.
    case falling(Change)
    /// The pressure stays within 2 hectopascals of the newest reading for the whole day.
    case steady

    /// How far the pressure goes from the newest reading, and when it gets there.
    public struct Change: Hashable, Sendable {
        /// How far, in hectopascals, never negative.
        public let size: Measurement<UnitPressure>
        /// The forecast hour it gets there.
        public let time: Date

        /// A change of `size` by `time`.
        public init(size: Measurement<UnitPressure>, time: Date) {
            self.size = size
            self.time = time
        }
    }

    /// The outlook `forecast` gives from `latest` at `now`, or `nil` when it holds no hour of the day
    /// ahead changing by 2 hectopascals or more and doesn't reach the last hour of that day, so it
    /// can't say whether the pressure stays steady.
    ///
    /// - Parameters:
    ///   - latest: The weather source's newest reading, which the changes are measured from.
    ///   - now: The time now; a forecast hour at or before it is past, and doesn't count.
    ///   - forecast: The forecast's readings, in any order; readings of other sources are passed over.
    /// - Complexity: O(*n* log *n*) for *n* readings.
    public init?(from latest: PressureReading, now: Date, forecast: some Sequence<PressureReading>) {
        // The day runs from now rather than from the reading: the words say "the next day" to the
        // person reading them, and a forecast held on the screen past its reading's hour (the next
        // fill is up to 15 minutes away, and an iPad's screen may sit longer) keeps a day ahead of
        // them rather than shrinking. From the reading when the clock is behind it, so no hour
        // before the reading counts. Rejected: the day from the reading with the past hours cut
        // off, a window that shrinks the longer the screen shows.
        let start = max(latest.timestamp, now)
        let end = start.addingTimeInterval(Self.window)
        let ahead = Moment.moments(of: forecast.filter { $0.source == .forecast })
            .filter { $0.timestamp > start && $0.timestamp <= end }
            .sorted { $0.timestamp < $1.timestamp }
        let base = latest.pressure.converted(to: .hectopascals).value
        // Sorted by time, so of hours equally far, `max` keeps the first: the earlier.
        guard let furthest = ahead.max(by: { abs($0.hectopascals - base) < abs($1.hectopascals - base) }) else {
            return nil
        }
        let change = furthest.hectopascals - base
        guard abs(change) < Self.steadyBand else {
            let peak = Change(size: Measurement(value: abs(change), unit: .hectopascals), time: furthest.timestamp)
            self = change > 0 ? .rising(peak) : .falling(peak)
            return
        }
        // Each forecast hour stands for the hour it starts, so one starting an hour before the end
        // reaches it.
        guard let last = ahead.last, last.timestamp >= end.addingTimeInterval(-Self.hour) else {
            return nil
        }
        self = .steady
    }

    /// How far ahead the outlook looks: twenty-four hours.
    static let window: TimeInterval = 24 * 60 * 60

    /// An hour, the forecast's spacing.
    static let hour: TimeInterval = 60 * 60

    // Wider than the trend's 1 hPa over three hours, as a day holds the atmospheric tide: the
    // pressure rises and falls twice a day by up to a hectopascal either side with no weather at
    // all, so a day's largest change from any hour reaches 1 hPa, and sometimes 2, on a calm day.
    // From 2 hPa, about 0.06 inHg, the change is the weather's: the trend's "falling fast" over
    // three hours, and a third of the 6 hPa a day Insights counts as a fall or a rise.
    // Rejected: the trend's 1 hPa, which the tide alone would pass most days.
    /// The smallest change either way that isn't steady: 2 hectopascals.
    static let steadyBand = 2.0
}
