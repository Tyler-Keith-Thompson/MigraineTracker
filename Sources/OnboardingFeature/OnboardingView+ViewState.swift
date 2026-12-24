import MigraineLog
import Onboarding

extension OnboardingView {
    /// What the onboarding shows: a case for each kind of page, and the sources screen.
    indirect enum ViewState: Hashable {
        /// The pages to show are being found.
        case preparing
        /// Weather as a common trigger.
        case weather
        /// Falling pressure, and how it differs from person to person.
        case pressure
        /// What Headfront does, and that it isn't medical advice.
        case headfront
        /// The permission `page` (motion, location, notifications, Health, the medications, the
        /// calendar or sync) at `step`; sync is refused once off, asking while turning it off.
        case permission(OnboardingPage, PermissionStep)
        /// Whether the person will share how they use the app, which they did on an earlier
        /// showing when `granted`.
        case sharing(granted: Bool)
        /// The main kind of pain, `kind` picked now.
        case mainKind(PainKind)
        /// The studies cited, with Back returning to `returningTo`.
        case sources(returningTo: ViewState)
        /// The person finished or skipped the onboarding.
        case finished

        /// The state of `page` when it only explains, asking nothing, so nothing elsewhere can
        /// decide it; nil for any other page.
        init?(explaining page: OnboardingPage) {
            switch page {
            case .weather: self = .weather
            case .pressure: self = .pressure
            case .headfront: self = .headfront
            default: return nil
            }
        }
    }
}
