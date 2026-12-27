import Afluent
import Foundation
import Hunches
import LocalNotificationsModule
import MigraineRiskService

// Apart from the model's main file, to keep it under the length limit: what the hunches' section
// asks of the model.
extension InsightsModel {
    /// Whether the person asked to be told when one of their hunches holds.
    var tellsWhenHunchesHold: Bool {
        hunchNotification.isOn
    }

    /// Keeps the hunch notification on and asks to allow notifications, as work that yields the
    /// person's answer.
    func turnOnHunchNotification() -> any AsynchronousUnitOfWork<NotificationPermission> {
        hunchNotification.turnOn()
    }

    /// Keeps the hunch notification off.
    func turnOffHunchNotification() {
        hunchNotification.turnOff()
    }

    // The write in a task of its own, as a refresh is: the section's task that asks for it is
    // cancelled when the person leaves the tab, and a save or a removal the person tapped must not
    // stop with it. The refresh after it is started as on an appearance, as the hunches' revision
    // moved, and waited for, so the builder closes, or the card goes, as the insights show the change.
    /// Keeps `hunch`, in place of the one with its identifier or as a new one, then brings the
    /// insights up to date for `locale`; and what came of it. Cancelling the caller stops neither
    /// the write nor its answer.
    func keep(_ hunch: Hunch, locale: Locale) async -> HunchWrite {
        let hunchStore = hunchStore
        let kept = await Self.writing("Keeping a hunch") { try await hunchStore.keep(hunch).execute() }.value
        guard kept else { return .failed }
        return await caughtUp(locale: locale) ? .done : .doneOutOfDate
    }

    /// Removes the hunch with the identifier `id`, then brings the insights up to date for `locale`;
    /// and what came of it. Until a refresh works, the hunch is in ``removedHunches``. Cancelling the
    /// caller stops neither the removal nor its answer.
    func remove(_ id: UUID, locale: Locale) async -> HunchWrite {
        let hunchStore = hunchStore
        let removed = await Self.writing("Removing a hunch") {
            do {
                try await hunchStore.remove(id).execute()
            } catch HunchStoreError.hunchNotFound {
                // Already gone, as a card shown from before its removal is: what the person asked for.
            }
        }.value
        guard removed else { return .failed }
        // Before the refresh, which empties it when it works, and which a caller gone meanwhile never starts.
        removedHunches.insert(id)
        return await caughtUp(locale: locale) ? .done : .doneOutOfDate
    }

    // The hunches add to the insights rather than making them, as the calendar does: when they can't
    // be read, the rest still shows, with a line that says so.
    /// The hunches kept, or `nil` when they can't be read.
    ///
    /// - Throws: `CancellationError` alone, when the read was cancelled.
    nonisolated static func hunches(in store: HunchStore) async throws(CancellationError) -> [Hunch]? {
        do {
            return try await store.hunches().execute()
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // A HunchStoreError, payload-free, or nothing else.
            logger.notice("Reading the hunches failed, so the insights leave them out: \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    // Nothing cancels the task, so a CancellationError can come only from the store; it fails the
    // write like any other, but isn't logged as a failure.
    /// The work of `write`, started now in a task of its own: true when it did, false when it failed.
    nonisolated private static func writing(
        _ stage: String,
        _ write: @escaping @Sendable () async throws -> Void
    ) -> Task<Bool, Never> {
        Task {
            do {
                try await write()
                return true
            } catch is CancellationError {
                onDeviceLogger.debug("InsightsModel: \(stage, privacy: .public) was cancelled")
                return false
            } catch {
                // A HunchStoreError, payload-free.
                logger.notice("\(stage, privacy: .public) failed: \(String(describing: error), privacy: .public)")
                return false
            }
        }
    }
}

/// What keeping or removing a hunch came to.
enum HunchWrite: Hashable {
    /// The hunches weren't changed.
    case failed
    /// The hunches were changed, and the insights follow.
    case done
    /// The hunches were changed, but the insights couldn't be worked out again, so those shown are
    /// from before the change.
    case doneOutOfDate
}
