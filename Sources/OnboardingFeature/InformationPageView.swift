import DesignSystem
import SwiftUI

/// An onboarding page that explains: its words, then Next, pinned, and Sources, when it is given
/// somewhere to show them, and Skip in words alone.
///
/// It keeps no state: each button calls the closure it was given, so the onboarding decides where
/// each one goes.
struct InformationPageView: View {
    let page: InformationPage
    let onNext: () -> Void
    /// Shows the sources of the page's figures; `nil` for a page with none, which has no Sources button.
    let onSources: (() -> Void)?
    let onSkip: () -> Void

    var body: some View {
        PageLayout(symbol: page.symbol, title: page.title, paragraphs: page.paragraphs) {
            PageButton(title: OnboardingCopy.next, hint: OnboardingCopy.nextHint, style: .primary, action: onNext)
        } more: {
            if let onSources {
                PageButton(title: OnboardingCopy.sources, hint: OnboardingCopy.sourcesHint, style: .text, action: onSources)
            }
            PageButton(title: OnboardingCopy.skip, hint: OnboardingCopy.skipHint, style: .text, action: onSkip)
        }
    }
}
