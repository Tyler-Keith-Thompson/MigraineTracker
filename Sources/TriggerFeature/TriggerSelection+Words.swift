import MigraineLog
import MigraineLogging

extension TriggerSelection {
    /// What the line under the toggles says when a save fails.
    static let notSavedWords = "That wasn't saved. Try again."

    /// What the line under the toggles and VoiceOver say of how the last save ended: "Saved: poor
    /// sleep, stress", "Saved: nothing came before it" once the last one is taken off, or "That wasn't
    /// saved. Try again."; nil before a save and while one runs.
    var outcomeWords: String? {
        switch self {
        case .changed(let entry): entry.triggers.savedWords
        case .notSaved: Self.notSavedWords
        case .saved, .saving: nil
        }
    }
}

extension Triggers {
    /// That these are saved, naming each: "Saved: poor sleep, stress", or "Saved: nothing came before
    /// it" when there are none.
    var savedWords: String {
        isEmpty ? "Saved: nothing came before it" : "Saved: \(names.joined(separator: ", "))"
    }
}
