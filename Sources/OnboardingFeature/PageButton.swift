import SwiftUI

/// One of an onboarding page's buttons: its words in `style`, read by VoiceOver with `hint`.
struct PageButton<Style: ButtonStyle>: View {
    let title: String
    let hint: String
    let style: Style
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
        }
        .buttonStyle(style)
        .accessibilityLabel(title)
        .accessibilityHint(hint)
    }
}
