import Foundation
import MigraineLog
import MigraineLogging
import SwiftUI

extension MigraineLogState {
    /// What the home screen says above its buttons in this state, naming the entry's kind, its time
    /// written with `timeOfDay`; or nil when it says nothing.
    func homeWords(_ timeOfDay: Date.FormatStyle) -> String? {
        switch self {
        case .ready, .saving:
            nil
        case .logged(let entry), .kept(let entry), .removing(let entry):
            "\(entry.kind.title) logged at \(entry.start.formatted(timeOfDay))"
        case .failed(let entry):
            "Your \(entry.kind.name) wasn't saved. Tap the button to try again."
        case .removed(let entry):
            "\(entry.kind.title) removed"
        case .notRemoved(let entry):
            "Your \(entry.kind.name) wasn't removed. You can delete it in History."
        }
    }
}

extension MigraineLogState {
    /// What the button that logs `kind` says in place of its offer: when the entry of that kind Undo
    /// can still take back was logged, or `nil` when there is none, one of another kind included.
    func confirmation(of kind: PainKind, _ timeOfDay: Date.FormatStyle) -> MainKindButton.Confirmation? {
        guard let entry = undoable, entry.kind == kind, let words = homeWords(timeOfDay) else { return nil }
        return MainKindButton.Confirmation(words: "Logged at \(entry.start.formatted(timeOfDay))", accessibilityLabel: words)
    }

    /// Whether the home screen's words say an entry was logged, which a check mark marks.
    var isLogged: Bool {
        switch self {
        case .logged, .kept, .removing: true
        case .ready, .saving, .removed, .notRemoved, .failed: false
        }
    }

    /// What a tap that ends in this state feels like: success once an entry is logged, an error when
    /// it wasn't saved, and nothing otherwise, Undo's time running out included.
    var feedback: SensoryFeedback? {
        switch self {
        case .logged: .success
        case .failed: .error
        case .ready, .saving, .kept, .removing, .removed, .notRemoved: nil
        }
    }

    // Not one being removed, which the log is about to let go of and while which the buttons are off.
    /// The entry the words are about while the log holds it, which another tap may repeat, or `nil`.
    var loggedEntry: MigraineEntry? {
        switch self {
        case .logged(let entry), .kept(let entry), .notRemoved(let entry): entry
        case .ready, .saving, .removing, .removed, .failed: nil
        }
    }
}
