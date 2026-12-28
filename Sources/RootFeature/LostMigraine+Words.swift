import Foundation
import MigraineLog
import MigraineLogging

extension LostMigraine {
    /// What the card says of the entry: "Your migraine wasn't saved", "Saving…" while it is tried again,
    /// "Your migraine still wasn't saved" each time that failed too, or "Migraine saved"; and of one to
    /// remove, "Your migraine wasn't removed", "Removing…", "Your migraine still wasn't removed" or
    /// "Migraine removed".
    var title: String {
        switch standing {
        case .failed: "Your \(entry.kind.name) wasn't \(change.pastTense)"
        case .tryingAgain: change.underWay
        case .failedAgain: "Your \(entry.kind.name) still wasn't \(change.pastTense)"
        case .done: "\(entry.kind.title) \(change.pastTense)"
        }
    }

    /// What VoiceOver calls the entry's "Try again": "Try again to remove your migraine of Tuesday,
    /// December 15 at 3:42 PM".
    ///
    /// - Parameter dates: How the entry's start is written.
    func tryAgainLabel(_ dates: LostMigraineDates) -> String {
        "Try again to \(change.verb) your \(entry.kind.name) of \(dates.dayAndTime(entry.start))"
    }

    /// What VoiceOver calls the entry's dismissal: what it leaves, or "Close" once the change is made.
    var dismissalLabel: String {
        switch (standing, change) {
        case (.done, _): "Close"
        case (_, .save): "Leave it unsaved"
        case (_, .removal): "Leave it in your log"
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

extension LostMigraine.Change {
    /// The change as something to do: "save".
    fileprivate var verb: String {
        switch self {
        case .save: "save"
        case .removal: "remove"
        }
    }

    /// The change as something done: "saved".
    fileprivate var pastTense: String {
        switch self {
        case .save: "saved"
        case .removal: "removed"
        }
    }

    /// What the card says while the change is tried again: "Saving…".
    fileprivate var underWay: String {
        switch self {
        case .save: "Saving…"
        case .removal: "Removing…"
        }
    }
}
