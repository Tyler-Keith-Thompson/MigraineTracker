import Afluent
import DependencyInjection
import Foundation
import Mockable

/// The unit the person wants pressure shown in, kept between launches.
@Mockable
public protocol PressureUnitPreference: Sendable {
    /// The unit the person picked, or ``PressureUnit/inchesOfMercury`` when they haven't picked one.
    var unit: PressureUnit { get }

    /// Keeps `unit` as the person's pick, for this launch and the ones after it, and tells every
    /// reader of ``unitUpdates()`` of it.
    ///
    /// - Parameter unit: The unit to show pressure in.
    func setUnit(_ unit: PressureUnit)

    /// Each unit the person picks from this call on, as they pick it, until the task reading it is
    /// cancelled.
    ///
    /// Every pick arrives, the same unit picked again included; one made before the call doesn't.
    ///
    /// - Returns: The picks, in the order they were made.
    func unitUpdates() -> AsyncStream<PressureUnit>
}

struct _PressureUnitPreference: PressureUnitPreference {
    // A non-Sendable reference held in a Sendable type: sound because Apple documents UserDefaults
    // as thread-safe, though Foundation doesn't mark it Sendable. The compiler accepts it because
    // the macro's resolver is @unchecked Sendable.
    @ConstructorInjected(Container.pressureUnitDefaults) var defaults: UserDefaults
    // The picks are told through a subject rather than by observing the defaults: the preference is
    // the one writer, and a subject reaches every reader in this process without bridging a
    // key-value observation of UserDefaults.
    private let picks = PassthroughSubject<PressureUnit>()

    var unit: PressureUnit {
        // A value this version doesn't know, from a later one or written by hand, counts as no pick.
        defaults.string(forKey: Self.key).flatMap(PressureUnit.init(rawValue:)) ?? .inchesOfMercury
    }

    func setUnit(_ unit: PressureUnit) {
        defaults.set(unit.rawValue, forKey: Self.key)
        picks.send(unit)
    }

    // The subscription is made here, so it holds every pick from this call on, and read in the
    // reader's own task as it asks for each pick, so the reader's cancellation ends the read.
    func unitUpdates() -> AsyncStream<PressureUnit> {
        let subscription = picks.makeSubscription()
        return AsyncStream(unfolding: { try? await subscription.next() })
    }

    /// The defaults key the unit is kept under.
    static let key = "pressureUnit"
}

extension Container {
    // Cached: the screen that sets the unit and whatever reads the picks each resolve the preference,
    // and the picks reach the readers only through the one preference's subject. Every read and write
    // of the unit still goes to the defaults.
    /// The person's pressure unit, which every screen that shows a pressure resolves.
    public static let pressureUnitPreference = Factory(scope: .cached) { _PressureUnitPreference() as PressureUnitPreference }

    // A setting, not health data, so it sits in the app's standard defaults, unsealed.
    /// The defaults the pressure unit preference keeps the person's pick in.
    package static let pressureUnitDefaults = Factory { UserDefaults.standard }
}
