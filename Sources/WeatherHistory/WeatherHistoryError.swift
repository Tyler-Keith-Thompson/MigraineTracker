/// Why the weather source gave no readings.
public enum WeatherHistoryError: Error, Sendable, Hashable {
    /// The request never got an answer: the device is offline, the connection dropped or timed out,
    /// or the request couldn't be sent.
    case transportFailed
    /// The weather source refused the request (a 4xx status), such as for a date it holds no data
    /// for.
    case rejected
    /// The weather source failed to answer it (a 5xx status) or was too busy to (429 Too Many
    /// Requests); it may answer later.
    case unavailable
    /// The answer wasn't the hourly weather asked for: not JSON, JSON of another shape, or
    /// values in other units than the request named.
    case malformedResponse
}
