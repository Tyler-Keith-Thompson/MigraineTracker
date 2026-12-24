/// A page of the onboarding, named by an identifier that stays the same from one version of the app
/// to the next, so the record of the pages a person has seen still reads after an update.
///
/// The cases are in the order the onboarding shows them.
public enum OnboardingPage: String, CaseIterable, Hashable, Sendable {
    /// Weather as a common migraine trigger.
    case weather
    /// Falling pressure, and how it differs from person to person.
    case pressure
    /// What Headfront does.
    case headfront
    /// Motion access, for the barometer.
    case motion
    /// The location.
    case location
    /// Whether the person shares how they use the app: usage analytics, crash reports and error
    /// logs.
    case sharing
    /// Notifications: the question when a risk turns high.
    case notifications
    /// The Health data the predictions learn from.
    case health
    /// The medications the predictions learn from.
    case medications
    /// How busy the person's calendar is.
    case calendar
    /// Sync with the person's other devices.
    case sync
    /// The kind of pain the one-tap button logs.
    case mainKind

    // Fixed rather than worked out from the cases: a page added later must not read as seen by a
    // person who finished the onboarding before it existed.
    /// The pages the first onboarding held, which a person who finished or skipped it has seen.
    public static let firstOnboarding: Set<OnboardingPage> = [.weather, .pressure, .headfront, .motion, .location, .sharing]

    /// The pages not in `seen`, in the order the onboarding shows them.
    ///
    /// - Parameter seen: The pages the person has seen.
    /// - Returns: Every page when `seen` is empty, none when it holds them all.
    /// - Complexity: O(*n*), where *n* is the number of pages.
    public static func unseen(given seen: Set<OnboardingPage>) -> [OnboardingPage] {
        allCases.filter { !seen.contains($0) }
    }
}
