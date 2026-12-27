import Afluent
import DependencyInjection
import Foundation
import Mockable

// A preference over UserDefaults rather than a FeatureFlag read through ExperimentationService's
// FlagClient, which the app already uses for PostHog's remote flags. This is a setting the person
// picks on their own device: nothing rolls it out, nothing answers for it but the switch, and there
// is nobody to report an exposure to. A client over it would need a vendor of our own to hold one
// Bool and would add only that vendor and its reasons. ExperimentationService would become the right
// one the day a feature is turned on for some people from outside the device.
/// Which optional features the person turned on, kept on this device between launches: none until
/// they turn one on.
///
/// The picks never leave the device, and need neither the network nor the person's consent to
/// share how they use the app.
@Mockable
public protocol OptionalFeaturePreference: Sendable {
    /// The features the person turned on; empty until they turn one on.
    var turnedOn: Set<OptionalFeature> { get }

    /// Keeps `feature` on, for this launch and the ones after it, and tells every reader of
    /// ``updates()``.
    func turnOn(_ feature: OptionalFeature)

    /// Keeps `feature` off, for this launch and the ones after it, and tells every reader of
    /// ``updates()``.
    func turnOff(_ feature: OptionalFeature)

    /// The features turned on after each change from this call on, until the task reading it is
    /// cancelled.
    ///
    /// Every change arrives, a feature given the value it had included; one made before the call
    /// doesn't.
    ///
    /// - Returns: The features on after each change, in the order the changes were made.
    func updates() -> AsyncStream<Set<OptionalFeature>>
}

struct _OptionalFeaturePreference: OptionalFeaturePreference {
    // A non-Sendable reference held in a Sendable type: sound because Apple documents UserDefaults
    // as thread-safe, though Foundation doesn't mark it Sendable. The compiler accepts it because
    // the macro's resolver is @unchecked Sendable.
    @ConstructorInjected(Container.optionalFeatureDefaults) var defaults: UserDefaults
    // Told through a subject rather than by observing the defaults, as the app's other switches do:
    // the preference is the one writer, and a subject reaches every reader in this process.
    private let changes = PassthroughSubject<Set<OptionalFeature>>()

    // A key a feature rather than one list of them, so turning one on never writes over another's
    // pick, and the key of a feature since removed is read by nothing.
    var turnedOn: Set<OptionalFeature> {
        Set(OptionalFeature.allCases.filter { defaults.bool(forKey: $0.key) })
    }

    func turnOn(_ feature: OptionalFeature) {
        defaults.set(true, forKey: feature.key)
        changes.send(turnedOn)
    }

    func turnOff(_ feature: OptionalFeature) {
        defaults.set(false, forKey: feature.key)
        changes.send(turnedOn)
    }

    // The subscription is made here, so it holds every change from this call on, and read in the
    // reader's own task, so the reader's cancellation ends the read.
    func updates() -> AsyncStream<Set<OptionalFeature>> {
        let subscription = changes.makeSubscription()
        return AsyncStream(unfolding: { try? await subscription.next() })
    }
}

extension OptionalFeature {
    /// The defaults key the feature's pick is kept under: "optionalFeature.allWeatherChart".
    fileprivate var key: String {
        "optionalFeature.\(rawValue)"
    }
}

extension Container {
    // Cached, as the app's other switches are: the changes reach their readers only through the one
    // preference's subject. Every read and write still goes to the defaults.
    /// Which optional features the person turned on, which Settings turns on and off and the app's
    /// first view hands to the screens that hold one.
    ///
    /// Tests register a `MockOptionalFeaturePreference`, or resolve the real one over
    /// `optionalFeatureDefaults`.
    public static let optionalFeaturePreference = Factory(scope: .cached) { _OptionalFeaturePreference() as OptionalFeaturePreference }

    // A setting, not health data, so it sits in the app's standard defaults, unsealed.
    /// The defaults the optional features' picks are kept in.
    package static let optionalFeatureDefaults = Factory { UserDefaults.standard }
}
