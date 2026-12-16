import Foundation

// The first reading of each minute rather than the minute's mean: the first can be kept the moment
// it comes, where a mean waits for the minute to end and is lost with it when the app goes away
// mid-minute. It is also the reading the histogram counts for a minute and the one compaction keeps.
// Rejected: capping inside the store, which would need a query over sealed rows on every append.
/// Lets through the first of each wall-clock minute's readings and holds back the rest, so the
/// history keeps at most one reading a minute.
///
/// Minutes are whole minutes since 1970, as the phone's clock gives them. A reading from another
/// minute than the last one let through is let through, an earlier one included, so a clock set
/// back starts recording again at once.
///
/// ```swift
/// var recorder = OncePerMinute()
/// recorder.admit(Date(timeIntervalSince1970: 60))  // true: the first of 00:01
/// recorder.admit(Date(timeIntervalSince1970: 119)) // false: still 00:01
/// recorder.admit(Date(timeIntervalSince1970: 120)) // true: the first of 00:02
/// ```
public struct OncePerMinute: Sendable, Hashable {
    /// The minute of the last reading let through, or nil before the first.
    private var lastMinute: Int?

    /// A recorder that has let nothing through yet.
    public init() {}

    /// Whether a reading taken at `timestamp` is the first of its minute, which it then remembers.
    ///
    /// - Parameter timestamp: When the reading was taken.
    /// - Returns: `true` when the reading should be kept: the last one let through was taken in
    ///   another minute, or none was.
    /// - Complexity: O(1).
    public mutating func admit(_ timestamp: Date) -> Bool {
        let minute = Self.minute(of: timestamp)
        guard minute != lastMinute else { return false }
        lastMinute = minute
        return true
    }

    // Clamped rather than trapping, as hours are (SealedPressureReading.hour(of:)).
    /// The minute `date` falls in, counted from 1970, rounded down.
    static func minute(of date: Date) -> Int {
        let minutes = (date.timeIntervalSince1970 / 60).rounded(.down)
        if minutes.isNaN { return 0 }
        if minutes >= Double(Int.max) { return .max }
        if minutes <= Double(Int.min) { return .min }
        return Int(minutes)
    }
}
