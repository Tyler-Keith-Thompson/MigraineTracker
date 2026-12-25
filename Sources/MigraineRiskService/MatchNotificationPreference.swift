import Afluent
import DependencyInjection
import Foundation
import LocalNotificationsModule
import Mockable

// In this module rather than beside the other preferences: the risk service reads it at every risk,
// and the permission turning it on asks for is the one this module's notifications need. Settings,
// which turns it on and off, already sits above the service.
/// Whether the person wants a notification when the forecast looks like the days of their own
/// episodes, kept between launches: off until they turn it on.
@Mockable
public protocol MatchNotificationPreference: Sendable {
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

struct _MatchNotificationPreference: MatchNotificationPreference {
    // A non-Sendable reference held in a Sendable type: sound because Apple documents UserDefaults
    // as thread-safe, though Foundation doesn't mark it Sendable. The compiler accepts it because
    // the macro's resolver is @unchecked Sendable.
    @ConstructorInjected(Container.matchNotificationDefaults) var defaults: UserDefaults
    @ConstructorInjected(Container.localNotifications) private var notifications: LocalNotifications

    var isOn: Bool {
        defaults.bool(forKey: Self.key)
    }

    // The pick is kept at once, before the work is built, and only the question waits for the work
    // to run: a person who turns it on and leaves the screen before the work runs, which cancels it,
    // or who leaves the sheet open and quits, still has it on, and is told once they allow
    // notifications in Settings. Rejected: keeping it inside the work, which a cancellation before it
    // started dropped while the switch showed it on.
    func turnOn() -> any AsynchronousUnitOfWork<NotificationPermission> {
        defaults.set(true, forKey: Self.key)
        let notifications = notifications
        return DeferredTask { try await notifications.requestPermission().execute() }
    }

    func turnOff() {
        defaults.set(false, forKey: Self.key)
    }

    /// The defaults key the pick is kept under.
    static let key = "forecastMatchNotification"
}

extension Container {
    // Unique: the defaults hold the pick, and this holds nothing else.
    /// Whether the person wants a notification when the forecast looks like their episodes' days,
    /// which Settings turns on and off and the risk service reads at every risk.
    public static let matchNotificationPreference = Factory { _MatchNotificationPreference() as MatchNotificationPreference }

    // A setting, not health data, so it sits in the app's standard defaults, unsealed.
    /// The defaults the match notification preference keeps the person's pick in.
    package static let matchNotificationDefaults = Factory { UserDefaults.standard }
}
