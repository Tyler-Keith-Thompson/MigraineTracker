/// Why the air quality source gave no air quality.
public enum AirQualityHistoryError: Error, Sendable, Hashable {
    /// The request never got an answer: the device is offline, the connection dropped or timed out,
    /// or the request couldn't be sent.
    case transportFailed
    /// The air quality source refused the request (a 4xx status), such as for a date it holds no
    /// data for.
    case rejected
    /// The air quality source failed to answer it (a 5xx status) or was too busy to (429 Too Many
    /// Requests); it may answer later.
    case unavailable
    /// The answer wasn't the hourly air quality asked for: not JSON, JSON of another shape, or
    /// values in other units than the source's own.
    case malformedResponse
}
