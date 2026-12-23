import Foundation
import MigraineLog
import MigraineLogging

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
    /// Whether the home screen's words say an entry was logged, which a check mark marks.
    var isLogged: Bool {
        switch self {
        case .logged, .kept, .removing: true
        case .ready, .saving, .removed, .notRemoved, .failed: false
        }
    }

    /// Whether this is the answer to a tap that logged an entry, which the screen marks with a haptic.
    var isJustLogged: Bool {
        if case .logged = self { true } else { false }
    }
}
