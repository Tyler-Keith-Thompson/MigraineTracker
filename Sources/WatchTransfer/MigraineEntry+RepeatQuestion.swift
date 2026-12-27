import Foundation
import MigraineLog

extension MigraineEntry {
    /// What the watch asks, on its screen or through Siri, before it logs pain that probably repeats
    /// this entry, its start written with `timeOfDay`: "You logged a headache at 3:44 PM. Log another?"
    package func repeatQuestion(_ timeOfDay: Date.FormatStyle) -> String {
        "You logged \(kind.nounPhrase) at \(start.formatted(timeOfDay)). Log another?"
    }
}
