import DesignSystem
import SwiftUI
import UIKit

/// What the home screen says in the pressure's place while motion access is off: that it is, and a
/// button that opens the app's page in Settings to turn it on.
struct MotionAccessMessage: View {
    /// The gap between the words and the button, the home screen's own between its parts.
    let spacing: CGFloat
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            PressureMessage(
                title: "Motion access is off",
                detail: "Turn on Motion & Fitness in Settings to read the barometer."
            )
            Button("Open Settings") {
                openSettings()
            }
            // Outlined: the one-tap log button pinned below stays the screen's one filled button.
            .buttonStyle(.compact)
            .accessibilityLabel("Open Settings to turn on Motion & Fitness")
        }
    }

    private func openSettings() {
        if let settings = URL(string: UIApplication.openSettingsURLString) {
            openURL(settings)
        }
    }
}
