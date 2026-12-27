import Foundation
import MigraineLog

extension MigraineEntry {
    /// What the screen asks before it logs pain that probably repeats this entry, its start written
    /// with `timeOfDay`: "You logged a headache at 3:44 PM. Log another?"
    func repeatQuestion(_ timeOfDay: Date.FormatStyle) -> String {
        "You logged \(kind.nounPhrase) at \(start.formatted(timeOfDay)). Log another?"
    }
}
