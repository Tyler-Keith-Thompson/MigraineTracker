import DesignSystem
import SwiftUI

// The chosen one differs by more than its color (ChoiceButtonStyle): bold text, a fill and a
// thicker outline, and VoiceOver's "selected".
/// A large choice of the Units and main kind pages: `title`, which VoiceOver reads as `label`, marked
/// when it is the one picked, and `pick`, which picks it.
struct SettingsChoice: View {
    let title: String
    let label: String
    let isSelected: Bool
    let pick: () -> Void

    var body: some View {
        Button(action: pick) {
            Text(title)
        }
        .buttonStyle(.choice(isSelected: isSelected))
        // A unit's name alone: VoiceOver would spell the symbol out letter by letter.
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

extension DynamicTypeSize {
    // Two to a row fit the narrowest iPhone's names up to the largest standard size; one at the
    // accessibility sizes, where two would break their words.
    /// How many choices go in a row at this text size.
    var settingsChoiceColumns: Int {
        isAccessibilitySize ? 1 : 2
    }
}
