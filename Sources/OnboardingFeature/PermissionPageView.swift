import DesignSystem
import SwiftUI

/// An onboarding page that explains a permission, then offers to ask for it with "Not now" under it in words alone,
/// or, once the person has answered, says what they chose with a button on. Skip, in words alone, is
/// under both.
///
/// It keeps no state: each button calls the closure it was given, so the onboarding decides where
/// each one goes. While the system's question shows, Allow and "Not now" are off and Skip stays on,
/// the way out should the question never be answered.
struct PermissionPageView: View {
    let page: PermissionPage
    let step: PermissionStep
    let onAllow: () -> Void
    let onContinue: () -> Void
    let onSkip: () -> Void

    var body: some View {
        PageLayout(symbol: page.symbol, title: page.title, paragraphs: page.paragraphs, answer: answer) {
            switch step {
            case .checking:
                // The answer is read in a moment; until then only Skip is offered.
                EmptyView()
            case .undecided, .asking:
                Group {
                    PageButton(title: page.allowTitle, hint: page.allowHint, style: .primary, action: onAllow)
                    PageButton(title: OnboardingCopy.notNow, hint: OnboardingCopy.notNowHint, style: .text, action: onContinue)
                }
                // No timeout: Core Motion and Core Location may never answer, and Skip is the way
                // out then, where a timeout could cut off a person still reading the question.
                .disabled(step == .asking)
            case .allowed, .refused:
                PageButton(title: page.continueTitle, hint: OnboardingCopy.continueHint, style: .primary, action: onContinue)
            }
        } more: {
            PageButton(title: OnboardingCopy.skip, hint: OnboardingCopy.skipHint, style: .text, action: onSkip)
        }
    }

    /// What the person chose, once they have answered.
    private var answer: String? {
        switch step {
        case .allowed: OnboardingCopy.allowed
        case .refused: OnboardingCopy.refused
        case .checking, .undecided, .asking: nil
        }
    }
}
