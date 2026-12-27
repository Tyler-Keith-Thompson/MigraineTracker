import Foundation

/// How old the weather behind an answer is, which Siri says once it is old.
package enum WeatherAge {
    // The watch's own limit for calling the weather old (PressureReport.staleAge).
    /// How old the weather may be before an answer gives its age: three hours.
    package static let staleAge: TimeInterval = 3 * 60 * 60

    /// Whether weather from `timestamp` is old enough at `now` for an answer to give its age.
    ///
    /// - Parameters:
    ///   - timestamp: The time the weather was for.
    ///   - now: The time now.
    package static func isStale(_ timestamp: Date, now: Date) -> Bool {
        now.timeIntervalSince(timestamp) > staleAge
    }

    // Only ever said past `staleAge`, so never "1 hours", nor "1 days", as the hours go on to two days.
    /// What Siri says before the answer: "The newest weather is 5 hours old.", in days once it is two days
    /// old, or `nil` while the weather is recent.
    ///
    /// - Parameters:
    ///   - timestamp: The time the weather was for.
    ///   - now: The time now.
    package static func sentence(_ timestamp: Date, now: Date) -> String? {
        guard isStale(timestamp, now: now) else { return nil }
        let hours = Int(now.timeIntervalSince(timestamp) / 3_600)
        return "The newest weather is \(hours < 48 ? "\(hours) hours" : "\(hours / 24) days") old."
    }
}
