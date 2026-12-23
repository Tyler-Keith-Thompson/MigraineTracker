import Foundation
import MigraineLog
import SwiftUI

// One set on the screen rather than a Bool in each part: the screen holds it, so ViewInspector reads
// what is open live (it can't read a child view's @State), and a part made again, as a kind's section
// is when the pick changes, keeps whether it was open.
/// A part of the insights screen the person opens and closes, each closed until opened.
enum InsightsDisclosure: Hashable {
    /// How the screen's comparisons work, under the note.
    case methodNotes
    /// The early signs of a kind's latest episodes.
    case alsoBefore(PainKind.Category)
    /// What the person noted before a kind's episodes.
    case noted(PainKind.Category)
    /// The person's hunches.
    case hunches
    /// The rest of one episode's card: the day after and how rare its change was.
    case episode(PainKind.Category, Date)
}

extension Binding where Value == Set<InsightsDisclosure> {
    /// Whether `part` is open, as a switch that opens or closes it.
    func isOpen(_ part: InsightsDisclosure) -> Binding<Bool> {
        Binding<Bool>(
            get: { wrappedValue.contains(part) },
            set: { isOpen in
                if isOpen {
                    wrappedValue.insert(part)
                } else {
                    wrappedValue.remove(part)
                }
            }
        )
    }
}
