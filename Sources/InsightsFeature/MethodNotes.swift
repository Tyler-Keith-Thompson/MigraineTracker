import DesignSystem
import SwiftUI

// In place rather than in a popover or a sheet: the notes read beside what they explain, and on an
// iPhone a popover becomes a sheet that covers the screen it is about.
/// The one short line under the insights' title, "Patterns, not causes. Not medical advice.", and
/// beside it a button (ⓘ) that shows under it, until tapped again, the method notes: the note in
/// full and how the screen's comparisons work.
struct MethodNotes: View {
    /// Whether the notes show.
    @Binding var isOpen: Bool
    @ScaledSpacing(.withinItem) private var spacing
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            layout {
                InlineNote(InsightsCopy.shortNote)
                    .accessibilityIdentifier("insightsNote")
                Button {
                    withAnimation(reduceMotion ? nil : .smooth) {
                        isOpen.toggle()
                    }
                } label: {
                    Image(systemName: isOpen ? "info.circle.fill" : "info.circle")
                }
                .buttonStyle(.icon)
                .accessibilityLabel(InsightsCopy.methodNotesLabel)
                .accessibilityValue(InsightsCopy.openness(isOpen))
                .accessibilityHint(isOpen ? "Hides how the patterns are found." : "Shows how the patterns are found.")
                .accessibilityIdentifier("methodNotesButton")
            }
            if isOpen {
                VStack(alignment: .leading, spacing: spacing) {
                    ForEach(InsightsCopy.methodNotes, id: \.self) { note in
                        InlineNote(note)
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("methodNotes")
                .transition(.opacity)
            }
        }
    }

    // At the accessibility text sizes the button goes under the line, so the line keeps the width.
    private var layout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: spacing))
            : AnyLayout(HStackLayout(alignment: .center, spacing: spacing))
    }
}
