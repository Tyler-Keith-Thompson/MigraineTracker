import DependencyInjection
import Foundation
import Mockable

/// The unit the person wants pressure shown in, kept between launches.
@Mockable
public protocol PressureUnitPreference: Sendable {
    /// The unit the person picked, or ``PressureUnit/inchesOfMercury`` when they haven't picked one.
    var unit: PressureUnit { get }

    /// Keeps `unit` as the person's pick, for this launch and the ones after it.
    ///
    /// - Parameter unit: The unit to show pressure in.
    func setUnit(_ unit: PressureUnit)
}

struct _PressureUnitPreference: PressureUnitPreference {
    // A non-Sendable reference held in a Sendable type: sound because Apple documents UserDefaults
    // as thread-safe, though Foundation doesn't mark it Sendable. The compiler accepts it because
    // the macro's resolver is @unchecked Sendable.
    @ConstructorInjected(Container.pressureUnitDefaults) var defaults: UserDefaults

    var unit: PressureUnit {
        // A value this version doesn't know, from a later one or written by hand, counts as no pick.
        defaults.string(forKey: Self.key).flatMap(PressureUnit.init(rawValue:)) ?? .inchesOfMercury
    }

    func setUnit(_ unit: PressureUnit) {
        defaults.set(unit.rawValue, forKey: Self.key)
    }

    /// The defaults key the unit is kept under.
    static let key = "pressureUnit"
}

extension Container {
    // Unique: the preference holds no state of its own, since every read and write goes to the
    // defaults.
    /// The person's pressure unit, which every screen that shows a pressure resolves.
    public static let pressureUnitPreference = Factory { _PressureUnitPreference() as PressureUnitPreference }

    // A setting, not health data, so it sits in the app's standard defaults, unsealed.
    /// The defaults the pressure unit preference keeps the person's pick in.
    package static let pressureUnitDefaults = Factory { UserDefaults.standard }
}
