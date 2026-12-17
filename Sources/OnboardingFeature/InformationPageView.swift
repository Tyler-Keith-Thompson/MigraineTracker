import SwiftUI

/// An onboarding page that explains: its words, then Next, Sources when it is given somewhere to
/// show them, and Skip.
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
            FullWidthButton(title: OnboardingCopy.next, hint: OnboardingCopy.nextHint, prominence: .primary, action: onNext)
            if let onSources {
                FullWidthButton(
                    title: OnboardingCopy.sources,
                    hint: OnboardingCopy.sourcesHint,
                    prominence: .secondary,
                    action: onSources
                )
            }
            FullWidthButton(title: OnboardingCopy.skip, hint: OnboardingCopy.skipHint, prominence: .secondary, action: onSkip)
        }
    }
}
