/// Why ``PostHogBatchEncoder`` left a record out of a batch's requests, which `HTTPDestination`
/// logs and reports as a drop.
enum PostHogEncodingError: Error, Sendable, Hashable {
    /// The record was tracked under no anonymous identifier: while sharing was off, or before the
    /// earliest the install keeps.
    case noAnonymousID
    /// The tracking plan has no schema of this event at this version.
    case unknownEvent(name: String, version: Int)
    /// The event's name starts with `$`, which PostHog keeps for its own events.
    case reservedEventName(name: String)
    /// The event isn't `Encodable`, the form its properties are read from; `@Event` makes it so.
    case notEncodable(name: String)
    /// A property's value has no JSON form: a NaN or an infinite number.
    case unrepresentableValue(event: String, property: String)
    /// The record's timestamp has no ISO 8601 form.
    case unrepresentableTimestamp
    /// The event's JSON is `byteCount` bytes, more than PostHog stores of one event, or than one
    /// request holds beside the envelope.
    case oversized(byteCount: Int)
}
