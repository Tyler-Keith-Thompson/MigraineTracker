import Foundation
import MigraineLog

// The logging's start isn't kept with the model: it moves only when an entry is backdated before
// the earliest one, and the model is fitted again within the hour anyway.
/// One kind's entries, and when the person began logging any kind: the hours a model of the kind
/// learns from.
struct KindLog {
    /// The kind's entries.
    let entries: [MigraineEntry]
    /// The start of the person's earliest entry of any kind: no hour before it counts as one without
    /// an entry.
    let loggingStart: Date
}
