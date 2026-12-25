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
    /// insights up to date for `locale`; and whether it was kept. Cancelling the caller stops neither
    /// the write nor its answer.
    func keep(_ hunch: Hunch, locale: Locale) async -> Bool {
        let hunchStore = hunchStore
        let kept = await Self.writing("Keeping a hunch") { try await hunchStore.keep(hunch).execute() }.value
        guard kept else { return false }
        await caughtUp(locale: locale)
        return true
    }

    /// Removes the hunch with the identifier `id`, then brings the insights up to date for `locale`;
    /// and whether it was removed. Cancelling the caller stops neither the removal nor its answer.
    func remove(_ id: UUID, locale: Locale) async -> Bool {
        let hunchStore = hunchStore
        let removed = await Self.writing("Removing a hunch") { try await hunchStore.remove(id).execute() }.value
        guard removed else { return false }
        await caughtUp(locale: locale)
        return true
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
