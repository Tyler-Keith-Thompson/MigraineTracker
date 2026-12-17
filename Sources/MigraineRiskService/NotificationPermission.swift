/// Whether the app may send the person notifications.
public enum NotificationPermission: Hashable, Sendable {
    /// The person hasn't been asked yet.
    case undecided
    /// The person let the app send notifications.
    case allowed
    /// The person refused, or turned them off in Settings.
    case denied
}
