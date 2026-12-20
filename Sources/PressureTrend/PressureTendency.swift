import BarometerService
import Foundation

// Named for the WMO's "pressure tendency", the change in station pressure over the last three
// hours that weather reports carry; the module takes the plainer "trend", which is what the screen
// calls it.
/// How the air pressure has changed over the last three and twenty-four hours, and whether that
/// makes it rising, steady or falling.
///
/// Each change is the newest reading's pressure less the pressure of the reading taken closest to
/// three (or twenty-four) hours before it, within half an hour either side. A change is `nil` when
/// the newest reading is more than half an hour older than the moment asked about, or when no
/// reading was taken within half an hour of that time before it. Gaps anywhere else don't matter.
///
/// The readings must be one series at one fixed reference level, such as the sea-level pressure a
/// weather source reports. A phone's barometer reads the pressure at the phone's own height, which
/// changes by about a hectopascal for every 8 meters climbed, so stairs, lifts and driving would
/// drown the weather in it.
///
/// Readings may come in any order. A reading another supersedes
/// (``/BarometerService/PressureReading/supersedes(_:)``), such as the weather source's estimate of
/// an hour still in progress once the hour's settled reading is there, doesn't count. Readings taken
/// at the same moment count as one, whose pressure is their median. Between two readings equally
/// close to the time asked for, the earlier counts.
///
/// ```swift
/// let tendency = PressureTendency(readings: history, at: .now)
/// // tendency.threeHourChange == Measurement(value: -2.4, unit: .hectopascals)
/// // tendency.trend == .fallingFast
/// ```
public struct PressureTendency: Hashable, Sendable {
    /// The change over the last three hours, in hectopascals: negative when the pressure fell, or
    /// `nil` when the readings can't tell.
    public let threeHourChange: Measurement<UnitPressure>?
    /// The change over the last twenty-four hours, in hectopascals: negative when the pressure
    /// fell, or `nil` when the readings can't tell.
    public let twentyFourHourChange: Measurement<UnitPressure>?

    /// Whether the pressure is rising, steady or falling, from ``threeHourChange``.
    public var trend: Trend {
        // In hectopascals, as the initializer makes every change.
        Trend(threeHourChange: threeHourChange?.value)
    }

    /// The tendency `readings` show at `now`.
    ///
    /// - Parameters:
    ///   - readings: The readings to work from, in any order. Only the newest and those within half
    ///     an hour of three and twenty-four hours before it count.
    ///   - now: The moment the tendency is for. The newest reading must be from no more than half an
    ///     hour before it; a reading after it counts as current.
    /// - Complexity: O(*n* log *n*) for *n* readings.
    public init(readings: some Sequence<PressureReading>, at now: Date) {
        let moments = Moment.moments(of: readings)
        guard let latest = moments.max(by: { $0.timestamp < $1.timestamp }),
              latest.timestamp >= now.addingTimeInterval(-Self.tolerance) else {
            threeHourChange = nil
            twentyFourHourChange = nil
            return
        }
        threeHourChange = moments.change(to: latest, over: Self.threeHours)
        twentyFourHourChange = moments.change(to: latest, over: Self.twentyFourHours)
    }

    /// How far from the time asked for a reading may be and still count: half an hour.
    static let tolerance: TimeInterval = 30 * 60
    /// Three hours, the span of a weather report's pressure tendency.
    static let threeHours: TimeInterval = 3 * 60 * 60
    /// Twenty-four hours.
    static let twentyFourHours: TimeInterval = 24 * 60 * 60
}

extension [Moment] {
    /// The change from the moment closest to `window` before `latest` to `latest`, or `nil` when no
    /// moment is within the tolerance of that time.
    fileprivate func change(to latest: Moment, over window: TimeInterval) -> Measurement<UnitPressure>? {
        let target = latest.timestamp.addingTimeInterval(-window)
        return filter { $0.distance(to: target) <= PressureTendency.tolerance }
            .min { ($0.distance(to: target), $0.timestamp) < ($1.distance(to: target), $1.timestamp) }
            .map { Measurement(value: latest.hectopascals - $0.hectopascals, unit: .hectopascals) }
    }
}
