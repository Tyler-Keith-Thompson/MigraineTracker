/// Which pages the onboarding shows.
public enum OnboardingShowing: Hashable, Sendable {
    /// Every page, as Settings shows it again.
    case everyPage
    /// The pages the person hasn't seen and hasn't decided elsewhere, as the app shows it at launch:
    /// every page the first time.
    case unseenPages
}
