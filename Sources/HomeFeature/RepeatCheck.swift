import Afluent
import Clocks
import Foundation
import MigraineLog
import os
import SwiftUI

/// Where a tap that logs pain stands before its entry is saved: whether the log is being looked
/// through for an entry it probably repeats, or the screen is asking about one.
enum RepeatCheck: Hashable {
    private static let logger = Logger(subsystem: "HomeFeature", category: "RepeatCheck")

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

    /// How long the log is waited for before the entry is saved without a question.
    static let timeout = Duration.seconds(1)

    // The sequence's timeout rather than the unit of work's: that one waits for the read to end once
    // it is cancelled, so a store that ignores cancellation would hold the save up.
    // A failed or late read counts as no repeat: an entry logged twice can be deleted, and one never
    // logged is lost. A save that then fails says so itself.
    /// The newest entry in `log` that `entry` probably repeats, or `nil` when there is none, the log
    /// can't be read, the read is cancelled, or it doesn't answer within ``timeout`` on `clock`.
    static func newestRepeat(of entry: MigraineEntry, in log: MigraineLogStore, clock: AnyClock<Duration>) async -> MigraineEntry? {
        let window = DateInterval(
            start: entry.start.addingTimeInterval(-MigraineEntry.repeatWindow),
            end: entry.start.addingTimeInterval(MigraineEntry.repeatWindow)
        )
        do {
            let reads = log.entries(in: window).eraseToAnyUnitOfWork().toAsyncSequence().timeout(timeout, clock: clock)
            for try await entries in reads {
                return entries
                    .filter { $0.isProbablyRepeated(by: entry.kind, at: entry.start) }
                    .max { $0.start < $1.start }
            }
        } catch is CancellationError {
            logger.debug("Looking through the log before a save was cancelled")
        } catch is TimeoutError {
            logger.notice("The log didn't answer within \(String(describing: timeout), privacy: .public), so the save goes on without it")
        } catch let error as MigraineLogError {
            // Payload-free, so it names the failure and carries nothing the person recorded.
            logger.notice("Reading the log before a save failed, so the save goes on: \(String(describing: error), privacy: .public)")
        } catch {
            // The store throws nothing else, but an error of unknown shape could carry a value.
            logger.notice("Reading the log before a save failed, so the save goes on: \(String(describing: error), privacy: .private)")
        }
        return nil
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
            let repeated = await RepeatCheck.newestRepeat(of: entry, in: log, clock: clock)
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
