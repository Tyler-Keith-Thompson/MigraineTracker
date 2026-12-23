import DependencyInjection
import Foundation
import MigrainePrediction
import Mockable

// In this module, as the match and hunch preferences are: the risk service reads it at every risk,
// and Settings, which picks it, already sits above the service.
/// The quiet hours the person picked, kept between launches: ``/MigrainePrediction/QuietHours/standard``,
/// 22:00 up to 08:00, until they pick others.
@Mockable
public protocol QuietHoursPreference: Sendable {
    /// The quiet hours picked, or the standard ones before any pick.
    var quietHours: QuietHours { get }

    /// Keeps `quietHours`, for this launch and the ones after it.
    ///
    /// - Parameter quietHours: The quiet hours picked.
    func pick(_ quietHours: QuietHours)
}

struct _QuietHoursPreference: QuietHoursPreference {
    // A non-Sendable reference held in a Sendable type: sound because Apple documents UserDefaults
    // as thread-safe, though Foundation doesn't mark it Sendable. The compiler accepts it because
    // the macro's resolver is @unchecked Sendable.
    @ConstructorInjected(Container.quietHoursDefaults) var defaults: UserDefaults

    // Both minutes or neither: a pick is written whole, so one without the other, or one out of range,
    // is a defaults file changed by hand, and reads as the standard hours.
    var quietHours: QuietHours {
        guard let start = defaults.object(forKey: Self.startKey) as? Int, let end = defaults.object(forKey: Self.endKey) as? Int,
              let picked = try? QuietHours(start: start, end: end) else { return .standard }
        return picked
    }

    func pick(_ quietHours: QuietHours) {
        defaults.set(quietHours.start, forKey: Self.startKey)
        defaults.set(quietHours.end, forKey: Self.endKey)
    }

    /// The defaults key the start's minute is kept under.
    static let startKey = "quietHoursStart"
    /// The defaults key the end's minute is kept under.
    static let endKey = "quietHoursEnd"
}

extension Container {
    // Unique: the defaults hold the pick, and this holds nothing else.
    /// The quiet hours the person picked, which Settings picks and the risk service reads at every
    /// risk.
    public static let quietHoursPreference = Factory { _QuietHoursPreference() as QuietHoursPreference }

    // A setting, not health data, so it sits in the app's standard defaults, unsealed.
    /// The defaults the quiet hours preference keeps the person's pick in.
    package static let quietHoursDefaults = Factory { UserDefaults.standard }
}
