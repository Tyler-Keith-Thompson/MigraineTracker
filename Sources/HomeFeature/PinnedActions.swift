import DesignSystem
import MigraineLog
import SwiftUI

/// The buttons pinned to the bottom of the home screen: the one that logs the main kind of pain, and
/// with it what `PinnedCompanion` says: the text button that logs another kind, Undo, or nothing.
///
/// They span the width between the margins, or in a regular width the readable width, centered, the
/// second button centered under the capsule. In a compact height (an iPhone held sideways) two rows
/// of buttons would take a third of the screen, so the text button goes beside the capsule, on the
/// trailing side, as wide as its words.
struct PinnedActions<Main: View, Other: View>: View {
    /// What is pinned with the main button.
    let companion: PinnedCompanion
    /// Whether an entry is being saved or removed, which holds Undo off.
    let isBusy: Bool
    /// The button that logs the main kind.
    let mainButton: Main
    /// The button that logs another kind.
    let otherKindButton: Other
    /// Takes an entry back.
    let undo: (MigraineEntry) -> Void
    // The gap between the buttons grows with the text; the side margin stays fixed (Spacing.margin).
    @ScaledSpacing(.withinItem) private var lineSpacing
    @ScaledSpacing(.betweenGroups) private var gutter

    // Spelled out, as the private spacing would make the memberwise one private.
    init(
        companion: PinnedCompanion,
        isBusy: Bool,
        mainButton: Main,
        otherKindButton: Other,
        undo: @escaping (MigraineEntry) -> Void
    ) {
        self.companion = companion
        self.isBusy = isBusy
        self.mainButton = mainButton
        self.otherKindButton = otherKindButton
        self.undo = undo
    }

    var body: some View {
        if companion == .otherKindBeside {
            HStack(spacing: gutter) {
                mainButton.pinnedActionWidth()
                otherKindButton.fixedSize()
            }
        } else {
            // The main button stays the same view as what is under it changes, so VoiceOver's focus,
            // on it when a tap is answered, stays there, with Undo the next thing after it.
            VStack(spacing: lineSpacing) {
                mainButton
                switch companion {
                case .otherKindBeside, .otherKindUnder, .otherKindOnOneLine:
                    otherKindButton
                case .undo(let entry):
                    UndoButton(kind: entry.kind) { undo(entry) }
                        .disabled(isBusy)
                case .nothing:
                    EmptyView()
                }
            }
            .pinnedActionWidth()
        }
    }
}
