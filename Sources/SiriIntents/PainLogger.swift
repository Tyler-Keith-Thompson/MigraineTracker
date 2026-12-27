import Afluent
import Clocks
import DependencyInjection
import Foundation
import HealthService
import IntentSupport
import MigraineLog
import MigraineLogging

/// Logs pain for Siri and Shortcuts, and words the answer.
///
/// It works while the device is locked, once it has been unlocked after it started: the log's file and
/// the key it is sealed with are readable from then on. Before that first unlock nothing can be saved,
/// and it throws ``Failure/notSaved``.
struct PainLogger: Sendable {
    /// Why nothing was logged, in the words Siri says.
    enum Failure: Error, Hashable, CustomLocalizedStringResourceConvertible {
        /// The start given hasn't come yet.
        case startStillToCome
        /// The log couldn't be written.
        case notSaved

        /// What Siri says.
        var sentence: String {
            switch self {
            case .startStillToCome:
                "That time hasn't come yet. When did it start?"
            case .notSaved:
                "That wasn't logged. If your device has just restarted, unlock it once and ask again. Otherwise, log it in Headfront."
            }
        }

        var localizedStringResource: LocalizedStringResource {
            "\(sentence)"
        }
    }

    /// Where a save stands: made, or not, as the entry probably repeats another the person must be asked
    /// about first.
    private enum Save {
        case made
        case probablyRepeated
    }

    // Only ever asked on an unlocked device. That it is asked says the log holds an entry of the kind
    // near the time, whatever its words, so on a locked one anyone could try kinds and times until it is.
    /// What Siri asks on an unlocked device before it logs an entry that probably repeats another.
    static let repeatQuestion = "You may have logged this already. Log another?"

    // Longer than Home waits (RepeatCheck.timeout): the process may have been started for this alone, with
    // the log's file still to open and its key to read.
    /// How long the log is waited for before the entry is saved without a question.
    static let lookupLimit = Duration.seconds(3)

    @ConstructorInjected(Container.deviceLock) private var lock: DeviceLock
    @ConstructorInjected(Container.siriLogQueue) private var saves: SerialTaskQueue
    @ConstructorInjected(Container.migraineLogStore) private var log: MigraineLogStore
    @ConstructorInjected(Container.mainPainKindPreference) private var mainKind: MainPainKindPreference
    @ConstructorInjected(Container.migraineLogClock) private var wallClock: WallClock
    @ConstructorInjected(Container.healthService) private var health: HealthService
    @ConstructorInjected(Container.unkeptMigraines) private var unkept: UnkeptMigraines
    @ConstructorInjected(Container.pendingHealthRemovals) private var removals: PendingHealthRemovals
    @ConstructorInjected(Container.lostMigraines) private var lost: LostMigraines
    @ConstructorInjected(Container.healthWriteQueue) private var healthQueue: SerialTaskQueue
    @ConstructorInjected(Container.siriIntentsClock) private var clock: AnyClock<Duration>

    // Locked, the device asks nothing and answers a repeat as it answers any other entry, so neither a
    // question nor the words tell what the log holds; nor do the words name the person's main kind. An
    // entry logged twice that way can be deleted. The lock is read at each of the two moments it decides
    // something, as the device may lock while the question waits for its answer.
    /// Logs pain of `kind` that started at `start`, and returns only once the log holds it.
    ///
    /// A migraine or a headache is then copied to Apple Health if the person has allowed it. On a locked
    /// device nothing is asked, and the answer names the kind only when `kind` gave it.
    ///
    /// - Parameters:
    ///   - kind: The kind of pain, or `nil` for the person's main kind.
    ///   - start: When it started, or `nil` for now.
    ///   - locale: The language and region the answer's time is written for.
    ///   - calendar: The calendar and time zone the answer's day and time are told in.
    ///   - confirm: Asks the person ``repeatQuestion``, when the device is unlocked and the entry probably
    ///     repeats another; returns when they say to log it, and throws when they don't.
    /// - Returns: What Siri says: what was logged, when it started and where to delete it.
    /// - Throws: ``Failure``, or what `confirm` throws; nothing is logged then.
    func log(
        _ kind: PainKind?,
        startingAt start: Date?,
        locale: Locale,
        calendar: Calendar,
        confirmingRepeat confirm: () async throws -> Void
    ) async throws -> String {
        let now = wallClock.now
        let entry = MigraineEntry(start: start ?? now, kind: kind ?? mainKind.kind)
        guard entry.start <= now else { throw Failure.startStillToCome }
        if try await save(entry, unlessRepeated: true) == .probablyRepeated {
            // Outside the queue, so a question no one answers holds up no other entry.
            if await !lock.isLocked() {
                try await confirm()
            }
            _ = try await save(entry, unlessRepeated: false)
        }
        let namesKind = if kind == nil { await !lock.isLocked() } else { true }
        let when = SpokenTime.phrase(entry.start, now: now, locale: locale, calendar: calendar)
        return "Logged \(namesKind ? entry.kind.nounPhrase : "your pain") \(when). You can delete it in Headfront's History."
    }

    // The look and the save are one job, so of two requests at once the second finds the first's entry.
    // Saved as a screen that went away saves (`MigraineLogState`): kept at once, as nothing here offers
    // Undo, and copied to Health without asking for access, which would need the app in front. The record
    // of unkept migraines holds the entry until that copy, so a screen's catch-up doesn't write another.
    // The queue runs a job to its end whatever its caller does. So the subject tells it that the intent was
    // cancelled, when no one hears an answer, and nothing is saved after that; a save under way goes on,
    // and is answered for. One that then fails has no one left to tell, so the app's card tells it, as for
    // a screen that went away; otherwise Siri says so itself, and the app isn't told of it too.
    /// Saves `entry` after every save asked for before it, unless `unlessRepeated` is `true` and it
    /// probably repeats an entry in the log. When it isn't saved and the task was cancelled meanwhile, the
    /// entry goes in the app's record of the lost ones.
    ///
    /// - Throws: ``Failure/notSaved``, or `CancellationError` when the task is cancelled before the save
    ///   starts; nothing is saved then.
    private func save(_ entry: MigraineEntry, unlessRepeated: Bool) async throws -> Save {
        let cancelled = SingleValueSubject<Void>()
        let records = HealthSyncRecords(unkept: unkept, removals: removals)
        do {
            return try await withTaskCancellationHandler {
                try await saves.enqueue { [self] in
                    if unlessRepeated,
                       await RepeatLookup.newestRepeat(of: entry, in: log, within: Self.lookupLimit, clock: clock) != nil {
                        return .probablyRepeated
                    }
                    guard !cancelled.isCompleted else { throw CancellationError() }
                    let saved = await MigraineLogState.saving(entry)
                        .outcome(log: log, health: health, records: records, queue: healthQueue, undoClock: clock)
                    guard case .logged = saved else { throw Failure.notSaved }
                    HealthSync.save(entry, to: health, records: records, on: healthQueue)
                    return .made
                }
            } onCancel: {
                try? cancelled.send()
            }
        } catch Failure.notSaved where Task.isCancelled {
            await MainActor.run {
                MigraineLogState.failed(entry).abandon(health: health, records: records, lost: lost, queue: healthQueue)
            }
            throw Failure.notSaved
        }
    }
}

extension Container {
    // Unique: it holds nothing of its own; the stores it uses are cached.
    /// Logs pain for Siri and Shortcuts.
    static let painLogger = Factory { PainLogger() }

    // Cached: one queue, or two requests at once could both look before either saved.
    /// The queue Siri's saves to the log run on, one at a time.
    static let siriLogQueue = Factory(scope: .cached) { SerialTaskQueue() }
}
