import Foundation
#if canImport(UserNotifications)
    import UserNotifications
#endif

// No option on either action: without .foreground the answer is handled without opening the app,
// and without .authenticationRequired it works from the lock screen, as the person may be lying down
// with a migraine. Neither is .destructive: No removes nothing.
/// The notification category of a risk question: its Yes and No actions, answered from the lock
/// screen without opening the app.
public enum RiskQuestionCategory {
    /// The category's identifier, which every question's notification names.
    public static let identifier = "riskQuestion"
    /// The Yes action's identifier.
    public static let yesIdentifier = "riskQuestion.yes"
    /// The No action's identifier.
    public static let noIdentifier = "riskQuestion.no"
    /// The Yes action's title.
    public static let yesTitle = "Yes"
    /// The No action's title.
    public static let noTitle = "No"

    #if canImport(UserNotifications)
        /// The category to register with the system's notification center, as the app launches.
        public static var notificationCategory: UNNotificationCategory {
            UNNotificationCategory(
                identifier: identifier,
                actions: [
                    UNNotificationAction(identifier: yesIdentifier, title: yesTitle, options: []),
                    UNNotificationAction(identifier: noIdentifier, title: noTitle, options: [])
                ],
                intentIdentifiers: [],
                options: []
            )
        }
    #endif
}
