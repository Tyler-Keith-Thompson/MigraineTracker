import Afluent
import DependencyInjection
import Foundation
import Mockable

// The app's own switch, as HealthUsePreference is for the other Health data: iOS gives an app no way
// to give up the access it was granted. Apart from that switch, as HealthKit asks for the
// medications apart and a person may want one without the other.
/// Whether the person lets the app use the doses of their medications for its predictions, kept
/// between launches: on until they turn it off. While it is off, ``HealthService/healthSamples(in:)``
/// reads no dose, whatever medications the person shares in Health. The other Health data has a
/// switch of its own (``HealthUsePreference``).
@Mockable
public protocol MedicationUsePreference: Sendable {
    /// Whether the app may use the medications; `true` until the person turns it off.
    var isOn: Bool { get }

    /// Lets the app use the medications again, for this launch and the ones after it, and tells every
    /// reader of ``updates()``.
    func turnOn()

    /// Stops the app using the medications, for this launch and the ones after it, and tells every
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

struct _MedicationUsePreference: MedicationUsePreference {
    // A non-Sendable reference held in a Sendable type: sound because Apple documents UserDefaults
    // as thread-safe, though Foundation doesn't mark it Sendable. The compiler accepts it because
    // the macro's resolver is @unchecked Sendable.
    @ConstructorInjected(Container.medicationUseDefaults) var defaults: UserDefaults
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
    static let key = "medicationUse"
}

extension Container {
    // Cached, as the unit preferences are: the changes reach their readers only through the one
    // preference's subject. Every read and write still goes to the defaults.
    /// Whether the person lets the app use their medications for its predictions, which the Health
    /// service reads at every read of the samples and Settings turns on and off.
    ///
    /// Tests register a `MockMedicationUsePreference`, or resolve the real one over
    /// `medicationUseDefaults`.
    public static let medicationUsePreference = Factory(scope: .cached) { _MedicationUsePreference() as MedicationUsePreference }

    // A setting, not health data, so it sits in the app's standard defaults, unsealed.
    /// The defaults the medications switch is kept in.
    package static let medicationUseDefaults = Factory { UserDefaults.standard }
}
