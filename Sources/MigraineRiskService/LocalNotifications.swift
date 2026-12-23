import Afluent
import DependencyInjection
import Foundation
import Mockable
#if canImport(UserNotifications)
    import UserNotifications
#endif

/// One notification shown on the device at once: never pushed, as nothing leaves the device (charter
/// D5).
struct LocalNotification: Hashable, Sendable {
    /// What tells it from the app's other notifications; a new one with the same identifier replaces
    /// it.
    let identifier: String
    /// The notification's title.
    let title: String
    /// The notification's text.
    let body: String
    /// The category whose actions it offers, such as Yes and No, or `nil` for none.
    let categoryIdentifier: String?
    /// What the app reads back when the person answers it, such as which question it asked.
    let userInfo: [String: String]

    /// The notification `identifier` of `title` over `body`, offering the actions of the category
    /// `categoryIdentifier` (none unless given) and carrying `userInfo` (nothing unless given).
    init(identifier: String, title: String, body: String, categoryIdentifier: String? = nil, userInfo: [String: String] = [:]) {
        self.identifier = identifier
        self.title = title
        self.body = body
        self.categoryIdentifier = categoryIdentifier
        self.userInfo = userInfo
    }
}

/// Why a notification couldn't be shown.
enum LocalNotificationsError: Error, Hashable, Sendable {
    /// The system refused the notification.
    case cannotPost
}

// A seam because tests can't answer the system's permission sheet or see a notification, and the
// system's notification center refuses to start in a test process, which has no app bundle.
/// The system's local notifications: whether the person allows them, asking them, and showing one.
@Mockable
protocol LocalNotifications: Sendable {
    /// Whether the person allows notifications, as work that runs when it is executed.
    ///
    /// - Returns: Work that yields the permission and never throws but `CancellationError`.
    func permission() -> any AsynchronousUnitOfWork<NotificationPermission>

    /// Asks the person to allow notifications, with the system's sheet the first time, as work that
    /// runs when it is executed.
    ///
    /// - Returns: Work that yields the permission once the person answered, or as it was when they
    ///   were asked before, and never throws but `CancellationError`.
    func requestPermission() -> any AsynchronousUnitOfWork<NotificationPermission>

    /// Shows `notification` now, as work that runs when it is executed.
    ///
    /// - Parameter notification: What to show.
    /// - Returns: Work that shows it, and throws ``LocalNotificationsError/cannotPost`` when the
    ///   system refuses it, or `CancellationError` when it was cancelled.
    func post(_ notification: LocalNotification) -> any AsynchronousUnitOfWork<Void>
}

#if canImport(UserNotifications)
    // Alerts and sounds, no badge: a badge would stay on the icon after the day the risk was for.
    struct _LocalNotifications: LocalNotifications {
        func permission() -> any AsynchronousUnitOfWork<NotificationPermission> {
            DeferredTask { await UNUserNotificationCenter.current().permission }
        }

        func requestPermission() -> any AsynchronousUnitOfWork<NotificationPermission> {
            DeferredTask {
                let center = UNUserNotificationCenter.current()
                // A failure to ask leaves the permission as it was, which is what the person is told.
                _ = try? await center.requestAuthorization(options: [.alert, .sound])
                return await center.permission
            }
        }

        func post(_ notification: LocalNotification) -> any AsynchronousUnitOfWork<Void> {
            DeferredTask {
                let content = UNMutableNotificationContent()
                content.title = notification.title
                content.body = notification.body
                content.sound = .default
                if let category = notification.categoryIdentifier {
                    content.categoryIdentifier = category
                }
                content.userInfo = notification.userInfo
                do {
                    let request = UNNotificationRequest(identifier: notification.identifier, content: content, trigger: nil)
                    try await UNUserNotificationCenter.current().add(request)
                } catch {
                    throw LocalNotificationsError.cannotPost
                }
            }
        }
    }

    extension UNUserNotificationCenter {
        /// Whether the person allows notifications, as this app reads it.
        fileprivate var permission: NotificationPermission {
            get async {
                switch await notificationSettings().authorizationStatus {
                case .notDetermined: .undecided
                case .authorized, .provisional, .ephemeral: .allowed
                case .denied: .denied
                @unknown default: .denied
                }
            }
        }
    }
#else
    // Platforms without UserNotifications can't show one, and say the person refused.
    struct _LocalNotifications: LocalNotifications {
        func permission() -> any AsynchronousUnitOfWork<NotificationPermission> {
            DeferredTask { .denied }
        }

        func requestPermission() -> any AsynchronousUnitOfWork<NotificationPermission> {
            DeferredTask { .denied }
        }

        func post(_ notification: LocalNotification) -> any AsynchronousUnitOfWork<Void> {
            DeferredTask { throw LocalNotificationsError.cannotPost }
        }
    }
#endif

extension Container {
    // Unique: the system's center holds the state; this holds nothing.
    /// The system's local notifications, which tests replace.
    static let migraineRiskNotifications = Factory { _LocalNotifications() as LocalNotifications }
}
