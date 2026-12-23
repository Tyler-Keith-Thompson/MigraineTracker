import DependencyInjection
import Foundation

// In UserDefaults rather than with the risk models: that the person waved the offer away says nothing
// of their health, and it should hold across launches without a key. Rejected: a @Mockable preference
// of its own, as a test needs no more than defaults of its own (Container.homeDefaults).
/// Whether the person dismissed the home screen's offer of a notification, which then never shows
/// again; the person can still turn notifications on in the system's Settings.
struct NotificationOfferDismissal {
    /// The defaults the dismissal is kept in.
    let defaults: UserDefaults

    /// Whether the person dismissed the offer.
    var isDismissed: Bool {
        defaults.bool(forKey: Self.key)
    }

    /// Keeps that the person dismissed the offer.
    func dismiss() {
        defaults.set(true, forKey: Self.key)
    }

    private static let key = "homeNotificationOfferDismissed"
}

extension Container {
    // A factory rather than UserDefaults.standard read in place, so each test keeps its own.
    /// The defaults the home screen keeps its small choices in, such as a dismissed offer.
    package static let homeDefaults = Factory { UserDefaults.standard }
}
