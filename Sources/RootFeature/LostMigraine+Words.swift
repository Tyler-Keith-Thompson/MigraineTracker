import Foundation
import MigraineLog
import MigraineLogging

extension LostMigraine {
    /// What the card says of the change: "Your migraine wasn't saved", "Your migraine wasn't removed", "The
    /// new time of your migraine wasn't saved", "Your migraine wasn't changed to joint pain" or "What came
    /// before your migraine wasn't saved"; "Saving…" and the like while it is tried again; the first with
    /// "still" each time that failed too; and once it is made, that it was.
    var title: String {
        switch standing {
        case .failed: "\(subject) wasn't \(change.pastTense)"
        case .tryingAgain: change.underWay
        case .failedAgain: "\(subject) still wasn't \(change.pastTense)"
        case .done: doneTitle
        }
    }

    /// What VoiceOver calls the change's "Try again": "Try again to remove your migraine of Tuesday,
    /// December 15 at 3:42 PM".
    ///
    /// - Parameter dates: How the entry's start is written.
    func tryAgainLabel(_ dates: LostMigraineDates) -> String {
        let named = "your \(entry.kind.name) of \(dates.dayAndTime(entry.start))"
        return switch change {
        case .save: "Try again to save \(named)"
        case .removal: "Try again to remove \(named)"
        case .edit(.start): "Try again to save the new time of \(named)"
        case .edit(.kind(let kind)): "Try again to change \(named) to \(kind.nounPhrase)"
        case .edit(.triggers): "Try again to save what came before \(named)"
        }
    }

    /// What VoiceOver calls the change's dismissal: what it leaves, or "Close" once the change is made.
    var dismissalLabel: String {
        switch (standing, change) {
        case (.done, _): "Close"
        case (_, .save): "Leave it unsaved"
        case (_, .removal): "Leave it in your log"
        case (_, .edit(.start)): "Leave its time as it was"
        case (_, .edit(.kind)): "Leave its kind as it was"
        case (_, .edit(.triggers)): "Leave what came before it as it was"
        }
    }

    /// When the entry started, as the log says: "It started Tuesday, December 15 at 3:42 PM.", or, of one
    /// whose new time wasn't saved, "The log still says Tuesday, December 15 at 3:42 PM."
    ///
    /// - Parameter dates: How the entry's start is written.
    func detail(_ dates: LostMigraineDates) -> String {
        switch (standing, change) {
        case (.failed, .edit(.start)), (.tryingAgain, .edit(.start)), (.failedAgain, .edit(.start)):
            "The log still says \(dates.dayAndTime(entry.start))."
        default:
            "It started \(dates.dayAndTime(entry.start))."
        }
    }

    /// What VoiceOver says as the card's words appear or change: the same words, the title first.
    ///
    /// - Parameter dates: How the entry's start is written.
    func announcement(_ dates: LostMigraineDates) -> String {
        "\(title). \(detail(dates))"
    }

    // Not "your migraine's time", as a kind can be "joint pain in the knees" or a name of the person's own.
    /// What wasn't changed, naming the entry: "Your migraine".
    private var subject: String {
        switch change {
        case .save, .removal, .edit(.kind): "Your \(entry.kind.name)"
        case .edit(.start): "The new time of your \(entry.kind.name)"
        case .edit(.triggers): "What came before your \(entry.kind.name)"
        }
    }

    /// What the card says once the change is made: "Migraine saved".
    private var doneTitle: String {
        switch change {
        case .save, .removal: "\(entry.kind.title) \(change.pastTense)"
        // The entry's kind is the new one by now.
        case .edit(.kind): "Changed to \(entry.kind.name)"
        case .edit(.start), .edit(.triggers): "\(subject) was saved"
        }
    }
}

extension LostMigraine.Change {
    /// The change as something done: "saved".
    fileprivate var pastTense: String {
        switch self {
        case .save, .edit(.start), .edit(.triggers): "saved"
        case .removal: "removed"
        case .edit(.kind(let kind)): "changed to \(kind.nounPhrase)"
        }
    }

    /// What the card says while the change is tried again: "Saving…".
    fileprivate var underWay: String {
        switch self {
        case .save, .edit(.start), .edit(.triggers): "Saving…"
        case .removal: "Removing…"
        case .edit(.kind): "Changing…"
        }
    }
}
