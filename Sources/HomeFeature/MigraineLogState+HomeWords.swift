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
