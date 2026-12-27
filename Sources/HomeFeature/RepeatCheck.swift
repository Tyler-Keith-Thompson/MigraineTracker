import Clocks
import MigraineLog
import MigraineLogging
import SwiftUI

/// Where a tap that logs pain stands before its entry is saved: whether the log is being looked
/// through for an entry it probably repeats, or the screen is asking about one.
enum RepeatCheck: Hashable {
    /// How long the log is waited for before the entry is saved without a question.
    static let timeout = Duration.seconds(1)

    /// No tap waits: none was made, or its entry was handed on to be saved or given up.
    case idle
    /// The log is being looked through for an entry this one, not saved yet, probably repeats; the
    /// buttons are off.
    case looking(for: MigraineEntry)
    /// The screen asks whether to log another of the kind of this entry, which a tap probably repeats.
    case asking(about: MigraineEntry)

    /// Whether the log is being looked through, which turns the buttons off as a save does.
    var isLooking: Bool {
        switch self {
        case .looking: true
        case .idle, .asking: false
        }
    }

    // Settable for the dialog, which writes nil as it goes. That can come after its button's action
    // moved on, so it ends only a question, never a look through the log.
    /// The entry the screen asks about, or `nil` while it asks nothing.
    var asked: MigraineEntry? {
        get {
            switch self {
            case .asking(let entry): entry
            case .idle, .looking: nil
            }
        }
        set {
            if let newValue {
                self = .asking(about: newValue)
            } else if asked != nil {
                self = .idle
            }
        }
    }
}

extension View {
    // The end of a look changes only the check it was started for: a screen that went away meanwhile
    // has saved the entry itself, and saving it here too would log it twice.
    /// Looks through `log` each time `check` starts looking, then asks about the newest entry the new
    /// one probably repeats, or hands the new one to `save` when there is none.
    ///
    /// - Parameters:
    ///   - check: Where the tap stands, moved on as the look ends.
    ///   - log: The migraine log to look through.
    ///   - clock: The clock the look's timeout runs on.
    ///   - save: Saves the entry looked for.
    /// - Returns: The view, with the task that looks.
    func followingRepeatCheck(
        _ check: Binding<RepeatCheck>,
        in log: MigraineLogStore,
        clock: AnyClock<Duration>,
        save: @escaping (MigraineEntry) -> Void
    ) -> some View {
        let current = check.wrappedValue
        return task(id: current) {
            guard case .looking(let entry) = current else { return }
            let repeated = await RepeatLookup.newestRepeat(of: entry, in: log, within: RepeatCheck.timeout, clock: clock)
            guard !Task.isCancelled, check.wrappedValue == current else { return }
            if let repeated {
                check.wrappedValue = .asking(about: repeated)
            } else {
                check.wrappedValue = .idle
                save(entry)
            }
        }
    }
}
