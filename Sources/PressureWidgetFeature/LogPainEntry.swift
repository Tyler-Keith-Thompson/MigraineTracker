import Foundation
import MigraineLog
import WatchTransfer
import WidgetKit

/// What the log widget shows from one moment on.
struct LogPainEntry: TimelineEntry, Equatable {
    /// When the widget shows this entry.
    let date: Date
    /// What it shows.
    let face: LogPainFace
}

/// What the log widget can show.
enum LogPainFace: Equatable {
    /// The button that logs pain of `kind`; `wasUnsaved` when the last try couldn't be saved.
    case button(PainKind, wasUnsaved: Bool)
    /// The entry logged lately, which another tap would probably repeat, and no button.
    case logged(MigraineEntry)
    /// No button, as the store that says which kind it would log can't be read.
    case unreadable
}

extension LogPainFace {
    /// What the widget shows at `date` to a person whose main kind of pain is `kind`.
    ///
    /// - Parameters:
    ///   - kind: The kind the button logs.
    ///   - log: What was logged on the watch lately.
    ///   - date: When the widget shows it.
    init(_ kind: PainKind, log: RecentLog, at date: Date) {
        if let entry = log.newestRepeat(of: kind, at: date) {
            self = .logged(entry)
        } else {
            self = .button(kind, wasUnsaved: log.isUnsaved(kind, at: date))
        }
    }

    /// The words on the button, in the button's place or, when there is none to log with, where to log:
    /// "Log migraine", "Migraine logged at 3:44 PM". VoiceOver says the same.
    ///
    /// - Parameter timeOfDay: How the entry's start is written.
    func title(_ timeOfDay: Date.FormatStyle) -> String {
        switch self {
        case .button(let kind, _): "Log \(kind.name)"
        case .logged(let entry): "\(entry.kind.title) logged at \(entry.start.formatted(timeOfDay))"
        case .unreadable: "Open Headfront to log pain"
        }
    }

    /// The words over the button once a try couldn't be saved, or `nil`.
    var note: String? {
        switch self {
        case .button(_, wasUnsaved: true): "Wasn't saved. Try again."
        case .button, .logged, .unreadable: nil
        }
    }
}
