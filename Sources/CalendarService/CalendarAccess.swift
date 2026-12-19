/// Whether the person lets the app read their calendar.
public enum CalendarAccess: Hashable, Sendable {
    /// They haven't been asked.
    case notDetermined
    /// They let the app read their events.
    case allowed
    /// They refused, or let the app only add events, which reads none.
    case refused
    /// A restriction on the device, such as Screen Time or a profile the device is managed by,
    /// forbids it; the person can't turn it on in the app's settings.
    case restricted
}
