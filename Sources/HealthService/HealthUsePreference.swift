import Afluent
import DependencyInjection
import Foundation
import Mockable

// The app's own switch, beside what the person shares in Health: iOS gives an app no way to give up
// the access it was granted, so a person who wants the app to stop reading their Health data turns
// this off. In this module rather than one of its own or Settings: the service reads it at every
// read, and every caller then stops at once. Rejected: a module of the switches alone (one more
// module for three small types), and SettingsFeature (the services below it couldn't read it).
// Apart from the medications' switch: HealthKit asks for them apart, and a person may want one
// without the other.
/// Whether the person lets the app use their Health data, for its predictions and on History's chart of
/// all the weather, kept between launches: on until they turn it off. While it is off,
/// ``HealthService/healthSamples(in:)`` and ``HealthService/healthSamples(of:in:)`` read no
/// ``HealthDataType``, whatever the person shares in Health. The medications have a switch of their
/// own (``MedicationUsePreference``), and the headaches written to Health and read back don't
/// depend on it.
@Mockable
public protocol HealthUsePreference: Sendable {
    /// Whether the app may use the Health data; `true` until the person turns it off.
    var isOn: Bool { get }

    /// Lets the app use the Health data again, for this launch and the ones after it, and tells every
    /// reader of ``updates()``.
    func turnOn()

    /// Stops the app using the Health data, for this launch and the ones after it, and tells every
    /// reader of ``updates()``.
    func turnOff()

    /// Each value the switch is given from this call on, as it is given, until the task reading it
    /// is cancelled.
    ///
    /// Every change arrives, the same value given again included; one made before the call doesn't.
    ///
    /// - Returns: The values, in the order they were given.
    func updates() -> AsyncStream<Bool>
}

struct _HealthUsePreference: HealthUsePreference {
    // A non-Sendable reference held in a Sendable type: sound because Apple documents UserDefaults
    // as thread-safe, though Foundation doesn't mark it Sendable. The compiler accepts it because
    // the macro's resolver is @unchecked Sendable.
    @ConstructorInjected(Container.healthUseDefaults) var defaults: UserDefaults
    // Told through a subject rather than by observing the defaults, as the unit preferences do: the
    // preference is the one writer, and a subject reaches every reader in this process.
    private let changes = PassthroughSubject<Bool>()

    var isOn: Bool {
        // Unset until the person turns it off, which object(forKey:) tells apart from false.
        defaults.object(forKey: Self.key) as? Bool ?? true
    }

    func turnOn() {
        defaults.set(true, forKey: Self.key)
        changes.send(true)
    }

    func turnOff() {
        defaults.set(false, forKey: Self.key)
        changes.send(false)
    }

    // The subscription is made here, so it holds every change from this call on, and read in the
    // reader's own task, so the reader's cancellation ends the read.
    func updates() -> AsyncStream<Bool> {
        let subscription = changes.makeSubscription()
        return AsyncStream(unfolding: { try? await subscription.next() })
    }

    /// The defaults key the switch is kept under.
    static let key = "healthUse"
}

extension Container {
    // Cached, as the unit preferences are: the changes reach their readers only through the one
    // preference's subject. Every read and write still goes to the defaults.
    /// Whether the person lets the app use their Health data, which the Health
    /// service reads at every read of the samples and Settings turns on and off.
    ///
    /// Tests register a `MockHealthUsePreference`, or resolve the real one over
    /// `healthUseDefaults`.
    public static let healthUsePreference = Factory(scope: .cached) { _HealthUsePreference() as HealthUsePreference }

    // A setting, not health data, so it sits in the app's standard defaults, unsealed.
    /// The defaults the Health data switch is kept in.
    package static let healthUseDefaults = Factory { UserDefaults.standard }
}
