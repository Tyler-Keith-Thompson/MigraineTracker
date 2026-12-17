import Foundation

// Greedy from the oldest missing hour: each request starts at the oldest hour not yet covered and
// takes every missing hour within the longest span a request may cover, which no other choice of
// requests beats. A request may cover held hours between missing ones; the caller keeps only the
// hours it lacked.
/// The requests that fetch every missing hour of some gaps from the weather source in as few
/// requests as can do it: each to the API that holds its hours, and none longer than
/// ``maximumSpan``.
///
/// Hours from the start of the GMT day ``forecastSpan`` before now on go to the forecast API, and
/// older ones to the archive, so no request mixes the two.
public struct BackfillPlan: Hashable, Sendable {
    /// The requests, oldest first: from the start of each one's first missing hour to the end of its
    /// last. No two share an hour.
    public let requests: [BackfillRequest]

    /// How far back the forecast API holds hours: 92 days before the start of today, in GMT.
    public static let forecastSpan: TimeInterval = 92 * 24 * 3_600
    /// The longest span one request covers: 92 days, which keeps an answer under about 170 KB.
    public static let maximumSpan: TimeInterval = 92 * 24 * 3_600

    /// The requests that fetch `gaps`' hours, as of `now`.
    ///
    /// - Parameters:
    ///   - gaps: The hours to fetch.
    ///   - now: The time the plan is made at, which sets where the forecast API's hours begin.
    /// - Complexity: O(*h*) for *h* missing hours.
    public init(filling gaps: WeatherGaps, now: Date) {
        let firstForecastHour = now.startOfGMTDayHour - Int(Self.forecastSpan / 3_600)
        let spanHours = Int(Self.maximumSpan / 3_600)
        let missing = gaps.stretches.flatMap { $0.start.hour ..< $0.end.hour }
        var requests: [BackfillRequest] = []
        var first: Int?
        var last = 0
        for hour in missing {
            if let start = first, hour < start + spanHours, (start < firstForecastHour) == (hour < firstForecastHour) {
                last = hour
                continue
            }
            if let start = first {
                requests.append(BackfillRequest(hours: start ... last, firstForecastHour: firstForecastHour))
            }
            first = hour
            last = hour
        }
        if let start = first {
            requests.append(BackfillRequest(hours: start ... last, firstForecastHour: firstForecastHour))
        }
        self.requests = requests
    }
}

/// One request of a ``BackfillPlan``: the hours it covers and the API it goes to.
public struct BackfillRequest: Hashable, Sendable {
    /// From the start of the first hour to fetch to the end of the last.
    public let interval: DateInterval
    /// The API that holds these hours.
    public let endpoint: WeatherHistoryEndpoint

    /// A request for `interval` to `endpoint`.
    ///
    /// - Parameters:
    ///   - interval: From the start of the first hour to fetch to the end of the last.
    ///   - endpoint: The API that holds these hours.
    public init(interval: DateInterval, endpoint: WeatherHistoryEndpoint) {
        self.interval = interval
        self.endpoint = endpoint
    }
}

extension BackfillRequest {
    /// The request for the GMT hours `hours`, to the forecast API when they start at or after
    /// `firstForecastHour` and to the archive otherwise.
    fileprivate init(hours: ClosedRange<Int>, firstForecastHour: Int) {
        self.init(
            interval: DateInterval(start: Date(hour: hours.lowerBound), end: Date(hour: hours.upperBound + 1)),
            endpoint: hours.lowerBound >= firstForecastHour ? .forecast : .archive
        )
    }
}

extension Date {
    /// The GMT hour, counted from the Unix epoch, that starts the GMT day this falls in.
    fileprivate var startOfGMTDayHour: Int {
        Int((timeIntervalSince1970 / 86_400).rounded(.down)) * 24
    }
}
