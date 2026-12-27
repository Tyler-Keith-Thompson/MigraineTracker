import Foundation
import MigraineLog
import MigraineLogging

extension LostMigraine {
    /// What the card says of the entry: "Your migraine wasn't saved", "Saving…" while it is tried again,
    /// "Your migraine still wasn't saved" each time that failed too, or "Migraine saved".
    var title: String {
        switch standing {
        case .notSaved: "Your \(entry.kind.name) wasn't saved"
        case .saving: "Saving…"
        case .stillNotSaved: "Your \(entry.kind.name) still wasn't saved"
        case .saved: "\(entry.kind.title) saved"
        }
    }

    /// When the entry started: "It started Tuesday, December 15 at 3:42 PM."
    ///
    /// - Parameter dates: How the entry's start is written.
    func detail(_ dates: LostMigraineDates) -> String {
        "It started \(dates.dayAndTime(entry.start))."
    }

    /// What VoiceOver says as the card's words appear or change: the same words, the title first.
    ///
    /// - Parameter dates: How the entry's start is written.
    func announcement(_ dates: LostMigraineDates) -> String {
        "\(title). \(detail(dates))"
    }
}
