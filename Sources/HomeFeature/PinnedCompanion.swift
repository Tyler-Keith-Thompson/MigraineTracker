import MigraineLog
import SwiftUI

// One value for the whole choice, so the pinned area, the card with the words after a tap and the
// end of what scrolls can't disagree: one Undo and one button for another kind, wherever each is.
// At the accessibility sizes there is room for one line under the main button and no more: Undo
// takes it while it can be used, as it is there for ten seconds and the other button always comes back.
/// What the home screen pins with the button that logs the main kind of pain, which decides where
/// Undo and the button for another kind are, and whether the words after a tap have a check mark.
enum PinnedCompanion: Equatable {
    /// The button for another kind, beside the main one: a compact height.
    case otherKindBeside
    /// The button for another kind, under the main one.
    case otherKindUnder
    /// The button for another kind, under the main one on one line: the accessibility text sizes.
    case otherKindOnOneLine
    /// Undo for the entry, under the main button: the accessibility text sizes, while Undo can take
    /// the entry back.
    case undo(MigraineEntry)
    /// Nothing: the accessibility text sizes in a compact height, which leaves no room for it.
    case nothing

    /// What is pinned with the main button.
    ///
    /// - Parameters:
    ///   - textSize: The text size.
    ///   - height: The height's size class, compact on an iPhone held sideways.
    ///   - undoable: The entry Undo can take back, or `nil` while there is none.
    init(textSize: DynamicTypeSize, height: UserInterfaceSizeClass?, undoable: MigraineEntry?) {
        self = switch (textSize.isAccessibilitySize, height == .compact) {
        case (false, true): .otherKindBeside
        case (false, false): .otherKindUnder
        case (true, true): .nothing
        case (true, false): undoable.map(Self.undo) ?? .otherKindOnOneLine
        }
    }

    /// Whether Undo is pinned, rather than in the card with the words after a tap.
    var isUndo: Bool {
        if case .undo = self { true } else { false }
    }

    // Only where Undo is pinned: its row takes the room the mark had, and the words would be cut under
    // the app's tab bar at the largest size. The same with Undo's time up, so nothing appears then.
    /// Whether the words that say an entry was logged have a check mark with them.
    var leavesRoomForCheckMark: Bool {
        !isUndo && self != .otherKindOnOneLine
    }

    /// Whether the button for another kind is at the end of what scrolls, as it isn't pinned.
    var leavesOtherKindToScroll: Bool {
        isUndo || self == .nothing
    }
}
