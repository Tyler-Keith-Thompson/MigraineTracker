import DesignSystem
import SwiftUI

// At the top of the home screen, above the pressure: while it shows, nothing the screen records is
// kept, so it comes before everything else. The words name what the person loses and what stays, and
// the question asks once before anything is removed, as nothing removed comes back on this device.
/// The home screen's panel for an earlier history this device can't open: what happened in plain
/// words and the large button that starts a new history, then the question that confirms it, and how
/// it went.
struct StartOverPanel: View {
    /// Where starting over stands, which each button moves on; the panel shows only while
    /// ``StartOverState/isShown``.
    let model: StartOverModel
    /// What the words call this device, "iPhone" or "iPad".
    let deviceName: String
    // Well over the 44-point minimum target at every text size, and growing with the text.
    @ScaledMetric(relativeTo: .title) private var buttonHeight: CGFloat = 72
    @ScaledMetric(relativeTo: .title) private var cornerRadius: CGFloat = 16
    @ScaledMetric(relativeTo: .title) private var messageSpacing: CGFloat = 12

    var body: some View {
        if state.isShown {
            VStack(spacing: messageSpacing) {
                words
                buttons
            }
            .accessibilityIdentifier("startOver")
        }
    }

    private var state: StartOverState { model.state }

    private var words: some View {
        let shown = copy(deviceName: deviceName)
        return VStack(spacing: messageSpacing) {
            Text(shown.title)
                .font(.titleBold)
                .foregroundStyle(Color.textPrimary)
                .accessibilityAddTraits(.isHeader)
            ForEach(shown.details, id: \.self) { detail in
                Text(detail)
                    .font(.bodyRegular)
                    .foregroundStyle(Color.textSecondary)
            }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var buttons: some View {
        switch state {
        case .offered:
            prominentButton("Start a new history", hint: "Asks before anything is removed.", action: model.startNewHistory)
        case .confirming:
            outlinedButton(
                "Start over",
                color: .actionDestructive,
                hint: "Removes the earlier history from this \(deviceName).",
                action: model.confirm
            )
            outlinedButton("Not now", color: .actionSecondary, hint: nil, action: model.notNow)
        case .startingOver:
            ProgressView()
                .accessibilityLabel("Starting a new history")
        case .failed:
            prominentButton("Try again", hint: "Starts a new history.", action: model.tryAgain)
        case .unneeded, .checking, .started:
            EmptyView()
        }
    }

    private func prominentButton(_ title: String, hint: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.titleBold)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: buttonHeight)
        }
        // The prominent style draws its label in white, which the text color must not override.
        .buttonStyle(.borderedProminent)
        .tint(Color.actionPrimary)
        .controlSize(.extraLarge)
        .accessibilityLabel(title)
        .accessibilityHint(hint)
    }

    // Outlined, and the color its words are in: the destructive color is made for words, and too pale
    // in dark mode to carry white ones on a fill.
    private func outlinedButton(_ title: String, color: Color, hint: String?, action: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        return Button(action: action) {
            Text(title)
                .font(.titleBold)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: buttonHeight)
                .foregroundStyle(color)
                .overlay { shape.strokeBorder(color, lineWidth: 2) }
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityHint(hint ?? "")
    }
}

extension StartOverPanel {
    /// The words the panel shows: a title and the lines under it.
    struct Copy {
        let title: String
        let details: [String]
    }

    /// The words for ``state``.
    ///
    /// - Parameter deviceName: What the words call this device, "iPhone" or "iPad".
    /// - Returns: The panel's title and the lines under it.
    func copy(deviceName: String) -> Copy {
        switch state {
        case .offered:
            Copy(
                title: "Your earlier history can't be opened on this \(deviceName)",
                details: [
                    "This \(deviceName) no longer has the key to your pressure readings and pain log.",
                    "New readings and pain you log can't be saved until you start a new history.",
                    "Your earlier history will be removed from this \(deviceName) and can't be brought back here."
                ]
            )
        case .confirming:
            Copy(
                title: "Start a new history?",
                details: [
                    "Your earlier readings and pain log will be removed from this \(deviceName). You can't undo this.",
                    "Nothing changes on your other devices."
                ]
            )
        case .startingOver:
            Copy(title: "Starting a new history", details: [])
        case .failed:
            Copy(
                title: "The new history didn't start",
                details: ["Unlock your \(deviceName) and try again."]
            )
        case .started:
            Copy(
                title: "A new history has started",
                details: ["New readings and the pain you log are saved from now on."]
            )
        case .unneeded, .checking:
            Copy(title: "", details: [])
        }
    }
}
