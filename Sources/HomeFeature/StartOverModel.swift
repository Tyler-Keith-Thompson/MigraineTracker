import Afluent
import Announcements
import DependencyInjection
import Hunches
import KeySharing
import MigraineLog
import Observation
import os
import PressureHistory
import SwiftUI

// A class the home screen holds rather than state of its own, as MigraineRiskModel is and for the
// same reason: ViewInspector reads a view's `@State` only at its initial value. Main actor, as the
// screen is: every change comes from the screen's tasks or a tap. It takes the services from the
// screen, which holds them (StartOverServices), rather than injecting them itself.
// The pass is run here, through the key sharing's own seam, rather than read from the pass the app
// ran at launch: passes run one at a time, so this one ends after any still running, and its outcome
// is where the device's keys stand now. Rejected: a status on DataKeySharing that the app's passes
// set and the screen follows, which would add API to the service for one screen, and still leave the
// screen to wait for a pass when none had ended yet.
/// What the home screen shows when the earlier history can't be opened on this device: nothing until
/// key sharing has had its say, then the offer to start a new history, the question that confirms it,
/// and how it went.
@MainActor
@Observable
final class StartOverModel {
    nonisolated private static let logger = Logger(subsystem: "HomeFeature", category: "StartOverModel")

    /// Where starting over stands.
    private(set) var state = StartOverState.unneeded

    /// Notes that a store failed in a way a missing key would explain, which starts a check when
    /// none has run or the last found nothing to offer.
    func storeFailed() {
        guard state == .unneeded else { return }
        state = .checking
    }

    /// Asks the person to confirm, after a tap on "Start a new history".
    func startNewHistory() {
        guard state == .offered else { return }
        state = .confirming
    }

    /// Starts over again, after a tap on "Try again" once it failed: the person confirmed already.
    func tryAgain() {
        guard state == .failed else { return }
        state = .startingOver
    }

    /// Starts over, after a tap on "Start over".
    func confirm() {
        guard state == .confirming else { return }
        state = .startingOver
    }

    /// Goes back to the offer, after a tap on "Not now".
    func notNow() {
        guard state == .confirming else { return }
        state = .offered
    }

    /// Notes that the screen went away: what a new history's start said has been read.
    func screenLeft() {
        guard state == .started else { return }
        state = .unneeded
    }

    /// Does what `current` waits on: the check, or starting over.
    ///
    /// Cancelling the task stops the check. Starting over runs to its end anyway, and only what the
    /// model shows after it waits on the task.
    ///
    /// - Parameters:
    ///   - current: The state the task was started for.
    ///   - services: The key sharing, which may still bring the missing key, and the stores
    ///     starting over clears.
    /// - Returns: Where starting over ended, which answers the person's tap; nil for a check, which
    ///   no tap asked for, and for a wait that was cancelled.
    func advance(from current: StartOverState, with services: StartOverServices) async -> StartOverState? {
        switch current {
        case .checking:
            let offered = await Self.missingKeyIsNotComing(services)
            guard !Task.isCancelled, let offered else { return nil }
            state = offered ? .offered : .unneeded
            return nil
        case .startingOver:
            let started = await Self.startOver(services).value
            guard !Task.isCancelled else { return nil }
            let answer = started ? StartOverState.started : .failed
            state = answer
            return answer
        case .unneeded, .offered, .confirming, .failed, .started:
            return nil
        }
    }
}

extension StartOverModel {
    // The stores are asked first, as most failures (a full disk, a locked phone) have nothing to do
    // with a key, and need no pass of key sharing, which reaches iCloud. A pass that throws, offline
    // or past its bound, says nothing of whether the key is coming, so nothing is offered: the next
    // store failure checks again. A pass that ends, sharing or waiting for another device or with no
    // iCloud account, has brought every key it can for now, so the stores are asked again.
    /// Whether a store holds records under a missing key once key sharing's pass has ended; nil when
    /// the pass or a check was cancelled.
    fileprivate static func missingKeyIsNotComing(_ services: StartOverServices) async -> Bool? {
        guard let before = await anyHolds(services) else { return nil }
        guard before else { return false }
        do {
            _ = try await services.sharing.run().execute()
        } catch is CancellationError {
            return nil
        } catch {
            logger.notice("Key sharing failed before the stores were checked again: \(String(describing: error), privacy: .public)")
            return false
        }
        return await anyHolds(services)
    }

    // The hunches too, though no failure of theirs starts the check: they are sealed under the same
    // key, so a history that can't be opened has hunches that can't either, and a start over that
    // left them would leave Insights failing on them for good.
    /// Whether the history, the log or the hunches hold records under a missing key, a check that
    /// fails counting as no; nil when a check was cancelled.
    private static func anyHolds(_ stores: StartOverServices) async -> Bool? {
        guard let historyHolds = await holds(stores.history.holdsRecordsUnderMissingKeys(), store: "history") else { return nil }
        guard let logHolds = await holds(stores.log.holdsRecordsUnderMissingKeys(), store: "log") else { return nil }
        guard let hunchesHold = await holds(stores.hunches.holdsRecordsUnderMissingKeys(), store: "hunches") else { return nil }
        return historyHolds || logHolds || hunchesHold
    }

    /// What `check` answers, false when it fails, nil when it was cancelled.
    private static func holds(_ check: any AsynchronousUnitOfWork<Bool>, store: String) async -> Bool? {
        do {
            return try await check.execute()
        } catch is CancellationError {
            return nil
        } catch {
            logger.error("Checking the \(store, privacy: .public)'s keys failed: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    // The history first, then the log, then the hunches, each removal running again from the start
    // harmlessly, so a failure part way is mended by trying again.
    // In a task of its own, as MigraineLogging saves and removes: the screen's task is cancelled when
    // the person leaves Home, and cancelling it here would stop between the removals, leaving the
    // history rekeyed while the log or the hunches still hold records under the missing key. Nothing cancels this
    // task, so a CancellationError can come only from a store, and counts as a failure Try again mends.
    /// The work of removing the records under missing keys from every store and making the new key,
    /// started now and not cancelled with the screen: true when it did, false when it failed.
    fileprivate nonisolated static func startOver(_ stores: StartOverServices) -> Task<Bool, Never> {
        Task {
            do {
                try await stores.history.removeRecordsUnderMissingKeys().execute()
                try await stores.log.removeRecordsUnderMissingKeys().execute()
                try await stores.hunches.removeRecordsUnderMissingKeys().execute()
                logger.info("Started a new history")
                return true
            } catch {
                logger.error("Starting a new history failed: \(String(describing: error), privacy: .public)")
                return false
            }
        }
    }
}

// A holder rather than four of the screen's own: nothing else on the screen reads the key sharing,
// and the stores, each sealed under the one data key, go together everywhere starting over reads them.
/// The key sharing and the stores starting over checks and clears, held from the container the
/// screen is made in.
struct StartOverServices: Sendable {
    @ConstructorInjected(Container.dataKeySharing) var sharing: DataKeySharing
    @ConstructorInjected(Container.pressureHistoryStore) var history: PressureHistoryStore
    @ConstructorInjected(Container.migraineLogStore) var log: MigraineLogStore
    @ConstructorInjected(Container.hunchStore) var hunches: HunchStore
}

extension View {
    /// Keeps `model` going: its check once a store has failed, and starting over once confirmed, when
    /// VoiceOver says how it went in the panel's words.
    ///
    /// - Parameters:
    ///   - model: The model to keep going.
    ///   - services: The key sharing, which may still bring the missing key, and the stores
    ///     starting over clears.
    ///   - announcements: Has VoiceOver say how starting over went.
    ///   - deviceName: What the words call this device, "iPhone" or "iPad".
    ///   - started: Called once a new history has started.
    /// - Returns: The view, with the task that does it.
    func followingStartOver(
        _ model: StartOverModel,
        with services: StartOverServices,
        announcements: AnnouncementService,
        deviceName: String,
        started: @escaping () -> Void
    ) -> some View {
        task(id: model.state) {
            guard let answer = await model.advance(from: model.state, with: services) else { return }
            announcements.announce(answer.copy(deviceName: deviceName).spoken)
        }
        .onChange(of: model.state) {
            if model.state == .started { started() }
        }
    }
}
