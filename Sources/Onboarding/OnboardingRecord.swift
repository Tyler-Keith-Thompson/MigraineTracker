import DependencyInjection
import Foundation
import Mockable

/// Whether the person has been through the onboarding, finishing it or skipping it, kept between
/// launches.
@Mockable
public protocol OnboardingRecord: Sendable {
    /// Whether the person has finished or skipped the onboarding, on this launch or an earlier one.
    var isFinished: Bool { get }

    /// Keeps that the person has finished or skipped the onboarding, for this launch and the ones
    /// after it.
    func markFinished()
}

struct _OnboardingRecord: OnboardingRecord {
    // A non-Sendable reference held in a Sendable type: sound because Apple documents UserDefaults
    // as thread-safe, though Foundation doesn't mark it Sendable. The compiler accepts it because
    // the macro's resolver is @unchecked Sendable.
    @ConstructorInjected(Container.onboardingDefaults) var defaults: UserDefaults

    var isFinished: Bool {
        // Nothing kept, as on a first launch, reads as false.
        defaults.bool(forKey: Self.key)
    }

    func markFinished() {
        defaults.set(true, forKey: Self.key)
    }

    /// The defaults key the record is kept under.
    static let key = "onboardingFinished"
}

extension Container {
    // Unique: the record holds nothing but its defaults, where every read and write goes.
    /// Whether the person has been through the onboarding, which the app's first view reads and the
    /// onboarding writes.
    public static let onboardingRecord = Factory { _OnboardingRecord() as OnboardingRecord }

    // A setting, not health data, so it sits in the app's standard defaults, unsealed.
    /// The defaults the onboarding record is kept in.
    package static let onboardingDefaults = Factory { UserDefaults.standard }
}
