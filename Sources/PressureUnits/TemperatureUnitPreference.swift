import Afluent
import DependencyInjection
import Foundation
import Mockable

/// The unit the person wants temperature shown in, kept between launches.
@Mockable
public protocol TemperatureUnitPreference: Sendable {
    /// The unit the person picked, or, when they haven't picked one, the unit of their region
    /// (``TemperatureUnit/init(region:)`` of `Locale.autoupdatingCurrent`).
    var unit: TemperatureUnit { get }

    /// Keeps `unit` as the person's pick, for this launch and the ones after it, and tells every
    /// reader of ``unitUpdates()`` of it.
    ///
    /// - Parameter unit: The unit to show temperature in.
    func setUnit(_ unit: TemperatureUnit)

    /// Each unit the person picks from this call on, as they pick it, until the task reading it is
    /// cancelled.
    ///
    /// Every pick arrives, the same unit picked again included; one made before the call doesn't.
    ///
    /// - Returns: The picks, in the order they were made.
    func unitUpdates() -> AsyncStream<TemperatureUnit>
}

// The pressure preference's shape, written again rather than shared through a generic preference:
// the two keep different keys and defaults, and a generic over two cases would cost more to read
// than these few lines.
struct _TemperatureUnitPreference: TemperatureUnitPreference {
    // A non-Sendable reference held in a Sendable type: sound because Apple documents UserDefaults
    // as thread-safe, though Foundation doesn't mark it Sendable. The compiler accepts it because
    // the macro's resolver is @unchecked Sendable.
    @ConstructorInjected(Container.temperatureUnitDefaults) var defaults: UserDefaults
    // Told through a subject rather than by observing the defaults, as the pressure preference does.
    private let picks = PassthroughSubject<TemperatureUnit>()

    // The region read each time rather than kept, so a person who changes it in Settings sees its
    // unit, until they pick one here.
    var unit: TemperatureUnit {
        // A value this version doesn't know, from a later one or written by hand, counts as no pick.
        defaults.string(forKey: Self.key).flatMap(TemperatureUnit.init(rawValue:)) ?? TemperatureUnit(region: .autoupdatingCurrent)
    }

    func setUnit(_ unit: TemperatureUnit) {
        defaults.set(unit.rawValue, forKey: Self.key)
        picks.send(unit)
    }

    // The subscription is made here, so it holds every pick from this call on, and read in the
    // reader's own task as it asks for each pick, so the reader's cancellation ends the read.
    func unitUpdates() -> AsyncStream<TemperatureUnit> {
        let subscription = picks.makeSubscription()
        return AsyncStream(unfolding: { try? await subscription.next() })
    }

    /// The defaults key the unit is kept under.
    static let key = "temperatureUnit"
}

extension Container {
    // Cached, as the pressure unit's is: the picks reach their readers only through the one
    // preference's subject.
    /// The person's temperature unit, which every screen that shows a temperature resolves.
    public static let temperatureUnitPreference = Factory(scope: .cached) { _TemperatureUnitPreference() as TemperatureUnitPreference }

    // A setting, not health data, so it sits in the app's standard defaults, unsealed.
    /// The defaults the temperature unit preference keeps the person's pick in.
    package static let temperatureUnitDefaults = Factory { UserDefaults.standard }
}
