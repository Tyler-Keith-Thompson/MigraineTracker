import DesignSystem
import SwiftUI

/// × on the callout of the moment held, which takes the selection off the chart.
struct ClearMomentButton: View {
    /// Clears the selection.
    let clear: () -> Void

    var body: some View {
        Button(action: clear) {
            Image(systemName: "xmark")
        }
        .buttonStyle(.icon)
        .accessibilityLabel("Clear")
        .accessibilityHint("Takes the selection off the chart")
        .accessibilityIdentifier("clearMoment")
    }
}

/// The button on the callout of the moment held that adds a migraine there.
struct AddAtMomentButton: View {
    /// What it says: "Add a migraine here".
    let words: String
    /// Whether the moment is still to come, where none can be added.
    let isForecast: Bool
    /// Adds a migraine at the moment, or nil while none can be added, when the button is off.
    let add: (() -> Void)?

    var body: some View {
        Button {
            add?()
        } label: {
            Text(words)
                .font(.footnoteRegular.weight(.semibold))
        }
        // It stays off for as long as the moment is held, so its words stay easy to read.
        .buttonStyle(isForecast ? .leadingText.disabledColor(.inkMuted) : .leadingText)
        .disabled(add == nil)
        .accessibilityLabel(words)
        .accessibilityHint(isForecast ? "A migraine can't be added in the forecast" : "Adds a migraine starting at the time selected")
        .accessibilityIdentifier("addMigraine")
    }
}
