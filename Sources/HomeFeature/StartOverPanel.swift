import DesignSystem
import SwiftUI

// At the top of the home screen, above the pressure: while it shows, nothing the screen records is
// kept, so it comes before everything else. The words name what the person loses and what stays, and
// the question asks once before anything is removed, as nothing removed comes back on this device.
/// The home screen's panel for an earlier history this device can't open: what happened in plain
/// words and the large button that starts a new history, then the question that confirms it, and how
/// it went, which VoiceOver says too, in the same words.
struct StartOverPanel: View {
    /// Where starting over stands, which each button moves on; the panel shows only while
    /// ``StartOverState/isShown``.
    let model: StartOverModel
    /// What the words call this device, "iPhone" or "iPad".
    let deviceName: String
    @ScaledSpacing(.betweenItems) private var itemSpacing
    @ScaledSpacing(.withinItem) private var lineSpacing

    var body: some View {
        if state.isShown {
            Card {
                VStack(alignment: .leading, spacing: itemSpacing) {
                    words
                    buttons
                }
            }
            .accessibilityIdentifier("startOver")
        }
    }

    private var state: StartOverState { model.state }

    private var words: some View {
        let shown = state.copy(deviceName: deviceName)
        return VStack(alignment: .leading, spacing: lineSpacing) {
            Text(shown.title)
                .font(.sectionHeading)
                .foregroundStyle(Color.ink)
                .accessibilityAddTraits(.isHeader)
            ForEach(shown.details, id: \.self) { detail in
                Text(detail)
                    .font(.bodyRegular)
                    .foregroundStyle(Color.inkMuted)
            }
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        // The panel spans the width between the margins; its sentences keep to the readable width.
        .leadingReadableWidth()
        .accessibilityElement(children: .combine)
    }

    // The panel's one way on is filled; once it asks, removing is outlined in the signal red, made
    // for words and too pale in dark mode to carry them on a fill, and Not now beside it in the front
    // blue.
    @ViewBuilder private var buttons: some View {
        switch state {
        case .offered:
            button("Start a new history", style: .primary, hint: "Asks before anything is removed.", action: model.startNewHistory)
        case .confirming:
            button("Start over", style: .destructive, hint: "Removes the earlier history from this \(deviceName).", action: model.confirm)
            button("Not now", style: .secondary, hint: "", action: model.notNow)
        case .startingOver:
            ProgressView()
                .tint(Color.front)
                .frame(maxWidth: .infinity)
                .accessibilityLabel("Starting a new history")
        case .failed:
            button("Try again", style: .primary, hint: "Starts a new history.", action: model.tryAgain)
        case .unneeded, .checking, .started:
            EmptyView()
        }
    }

    private func button(_ title: String, style: some ButtonStyle, hint: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(style)
            .accessibilityLabel(title)
            .accessibilityHint(hint)
    }
}

// The state's rather than the panel's, as VoiceOver says the same words.
extension StartOverState {
    /// The words the panel shows: a title and the lines under it.
    struct Copy {
        let title: String
        let details: [String]

        /// The words as one text, the title a sentence before the lines under it.
        var spoken: String {
            ([title] + details).joined(separator: ". ")
        }
    }

    /// The words for this state.
    ///
    /// - Parameter deviceName: What the words call this device, "iPhone" or "iPad".
    /// - Returns: The panel's title and the lines under it.
    func copy(deviceName: String) -> Copy {
        switch self {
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
