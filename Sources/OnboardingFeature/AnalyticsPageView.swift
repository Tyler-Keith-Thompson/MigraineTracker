import DesignSystem
import SwiftUI

/// The onboarding's last page: what sharing how the person uses Headfront means, then a button to
/// turn it on and "Not now", alike, so neither is the one the page pushes. Once it is on, from an
/// earlier showing, it says so with a button on. Skip is under both.
///
/// It keeps no state: each button calls the closure it was given, so the onboarding decides what
/// each one does.
struct AnalyticsPageView: View {
    let granted: Bool
    let onAllow: () -> Void
    let onContinue: () -> Void
    let onSkip: () -> Void
    // Given by OnboardingView rather than read from the environment here: ViewInspector builds a
    // child view outside SwiftUI, where an @Environment property holds the host's value only when the
    // library's byte-pattern injection finds exactly one match in the struct's bytes; when it
    // doesn't, the property reads the simulator's.
    /// What the words call this device, "iPhone" or "iPad".
    let deviceName: String

    var body: some View {
        let page = PermissionPage.analytics(deviceName: deviceName)
        PageLayout(symbol: page.symbol, title: page.title, paragraphs: page.paragraphs) {
            if granted {
                Text(OnboardingCopy.analyticsGranted)
                    .font(.title2Bold)
                    .foregroundStyle(Color.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                FullWidthButton(
                    title: page.continueTitle,
                    hint: OnboardingCopy.continueHint,
                    prominence: .primary,
                    action: onContinue
                )
            } else {
                // Both alike: an opt-in that makes yes stand out is a push, not a question.
                FullWidthButton(title: page.allowTitle, hint: page.allowHint, prominence: .secondary, action: onAllow)
                FullWidthButton(
                    title: OnboardingCopy.notNow,
                    hint: OnboardingCopy.analyticsNotNowHint,
                    prominence: .secondary,
                    action: onContinue
                )
            }
            FullWidthButton(title: OnboardingCopy.skip, hint: OnboardingCopy.skipHint, prominence: .secondary, action: onSkip)
        }
    }
}
