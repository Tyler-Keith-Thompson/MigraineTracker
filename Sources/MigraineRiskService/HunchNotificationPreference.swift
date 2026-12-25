import Afluent
import DependencyInjection
import Foundation
import LocalNotificationsModule
import Mockable

// The match notification preference's shape, written again rather than shared through a generic
// preference: the two keep different keys and are turned on in different screens, and a generic over
// two keys would cost more to read than these few lines. In this module for the same reason as that
// one: the risk service reads it at every risk, and turning it on asks for the permission this
// module's notifications need.
/// Whether the person wants a notification when one of their hunches holds, kept between launches:
/// off until they turn it on.
@Mockable
public protocol HunchNotificationPreference: Sendable {
    /// Whether the person turned the notification on; `false` until they do.
    var isOn: Bool { get }

    /// Keeps the notification on at once, for this launch and the ones after it, and asks the person
    /// to allow notifications, with the system's sheet the first time, as work that runs when it is
    /// executed.
    ///
    /// - Returns: Work that yields the permission once the person answered, or as it was when they
    ///   were asked before, and never throws but `CancellationError`.
    func turnOn() -> any AsynchronousUnitOfWork<NotificationPermission>

    /// Keeps the notification off, for this launch and the ones after it.
    func turnOff()
}

struct _HunchNotificationPreference: HunchNotificationPreference {
    // A non-Sendable reference held in a Sendable type: sound because Apple documents UserDefaults
    // as thread-safe, though Foundation doesn't mark it Sendable. The compiler accepts it because
    // the macro's resolver is @unchecked Sendable.
    @ConstructorInjected(Container.hunchNotificationDefaults) var defaults: UserDefaults
    @ConstructorInjected(Container.localNotifications) private var notifications: LocalNotifications

    var isOn: Bool {
        defaults.bool(forKey: Self.key)
    }

    // Kept at once, before the work is built, as the match notification's pick is: a person who
    // leaves the screen before the system asks still has it on.
    func turnOn() -> any AsynchronousUnitOfWork<NotificationPermission> {
        defaults.set(true, forKey: Self.key)
        let notifications = notifications
        return DeferredTask { try await notifications.requestPermission().execute() }
    }

    func turnOff() {
        defaults.set(false, forKey: Self.key)
    }

    /// The defaults key the pick is kept under.
    static let key = "hunchNotification"
}

extension Container {
    // Unique: the defaults hold the pick, and this holds nothing else.
    /// Whether the person wants a notification when one of their hunches holds, which Insights turns
    /// on and off and the risk service reads at every risk.
    public static let hunchNotificationPreference = Factory { _HunchNotificationPreference() as HunchNotificationPreference }

    // A setting, not health data, so it sits in the app's standard defaults, unsealed.
    /// The defaults the hunch notification preference keeps the person's pick in.
    package static let hunchNotificationDefaults = Factory { UserDefaults.standard }
}
