import DependencyInjection
import Foundation
import Mockable

/// Which pages of the onboarding the person has seen, answered or skipped, kept between launches, so
/// a later version shows them only the pages added since.
@Mockable
public protocol OnboardingRecord: Sendable {
    /// The pages the person has seen, on this launch or an earlier one; none on a first launch.
    ///
    /// A person who finished or skipped the onboarding before pages were recorded one by one has
    /// seen ``OnboardingPage/firstOnboarding``.
    var seenPages: Set<OnboardingPage> { get }

    /// Keeps `pages` as seen, beside those seen before, for this launch and the ones after it.
    ///
    /// - Parameter pages: The pages the person has now seen.
    func markSeen(_ pages: Set<OnboardingPage>)
}

extension OnboardingRecord {
    /// The pages the person hasn't seen, in the order the onboarding shows them.
    public var unseenPages: [OnboardingPage] {
        OnboardingPage.unseen(given: seenPages)
    }
}

struct _OnboardingRecord: OnboardingRecord {
    // A non-Sendable reference held in a Sendable type: sound because Apple documents UserDefaults
    // as thread-safe, though Foundation doesn't mark it Sendable. The compiler accepts it because
    // the macro's resolver is @unchecked Sendable.
    @ConstructorInjected(Container.onboardingDefaults) var defaults: UserDefaults

    var seenPages: Set<OnboardingPage> {
        Set(identifiers.compactMap(OnboardingPage.init(rawValue:)))
    }

    // Read, then written: only the onboarding writes, on the main actor, so no two writes race.
    // Identifiers this version doesn't know, kept by a later one, are written back as they were.
    func markSeen(_ pages: Set<OnboardingPage>) {
        let kept = Set(identifiers).union(pages.map(\.rawValue))
        defaults.set(kept.sorted(), forKey: Self.key)
    }

    /// The identifiers kept, or, before any were, the first onboarding's pages for a person who
    /// finished or skipped it.
    private var identifiers: [String] {
        if let identifiers = defaults.stringArray(forKey: Self.key) {
            return identifiers
        }
        // Read rather than rewritten: the old mark stays as it was, so this reads the same each
        // time until the first page is kept under the new key.
        return defaults.bool(forKey: Self.finishedKey) ? OnboardingPage.firstOnboarding.map(\.rawValue) : []
    }

    /// The defaults key the identifiers of the pages seen are kept under.
    static let key = "onboardingPagesSeen"

    /// The defaults key earlier versions kept whether the person finished or skipped the onboarding
    /// under.
    static let finishedKey = "onboardingFinished"
}

extension Container {
    // Unique: the record holds nothing but its defaults, where every read and write goes.
    /// Which pages of the onboarding the person has seen, which the app's first view reads and the
    /// onboarding writes.
    public static let onboardingRecord = Factory { _OnboardingRecord() as OnboardingRecord }

    // A setting, not health data, so it sits in the app's standard defaults, unsealed.
    /// The defaults the onboarding record is kept in.
    package static let onboardingDefaults = Factory { UserDefaults.standard }
}
