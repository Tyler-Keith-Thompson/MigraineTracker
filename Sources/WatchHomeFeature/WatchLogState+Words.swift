import Foundation
import MigraineLog
import SwiftUI
import WatchTransfer

extension WatchLogState {
    /// What the screen says in this state, naming the entry's kind, its time written with `timeOfDay`;
    /// or nil when it says nothing. An entry that wasn't saved says where to try again: the log button
    /// for `mainKind`, which it logs, and the button for another kind for any other.
    func words(_ timeOfDay: Date.FormatStyle, mainKind: PainKind) -> String? {
        switch self {
        case .ready, .saving:
            nil
        case .logged(let entry), .kept(let entry), .removing(let entry):
            "\(entry.kind.title) logged at \(entry.start.formatted(timeOfDay))"
        case .failed(let entry) where entry.kind != mainKind:
            "Your \(entry.kind.name) wasn't saved. Tap \"Log another kind of pain\" to try again."
        case .failed(let entry):
            "Your \(entry.kind.name) wasn't saved. Tap the button to try again."
        case .removed(let entry):
            "\(entry.kind.title) removed"
        case .notRemoved(let entry):
            "Your \(entry.kind.name) wasn't removed. You can delete it in History on your iPhone."
        }
    }

    /// Whether this is what a save or a removal ended in, which the screen brings into sight and
    /// VoiceOver says; not Undo's time running out, which no tap asked for.
    var answersATap: Bool {
        switch self {
        case .logged, .removed, .notRemoved, .failed: true
        case .ready, .saving, .kept, .removing: false
        }
    }

    /// What a tap that ends in this state feels like: success once an entry is logged, an error when
    /// it wasn't saved, and nothing otherwise.
    var feedback: SensoryFeedback? {
        switch self {
        case .logged: .success
        case .failed: .error
        case .ready, .saving, .kept, .removing, .removed, .notRemoved: nil
        }
    }
}
