/// Why a notification couldn't be shown.
package enum LocalNotificationsError: Error, Hashable, Sendable {
    /// The system refused the notification.
    case cannotPost
}
