import Afluent
import Clocks
import DependencyInjection
import Foundation
import IntentSupport
import MigraineLog
import os
import WatchTransfer

/// Logs pain on the watch for Siri, Shortcuts and the Smart Stack's button, and words Siri's answer.
struct PainLogger: Sendable {
    /// Why nothing was logged, in the words Siri says.
    enum Failure: Error, Hashable, CustomLocalizedStringResourceConvertible {
        /// No kind was said, and the report that names the person's main kind couldn't be read.
        case mainKindUnknown
        /// The watch's log couldn't be read or written.
        case notSaved

        /// What Siri says.
        var sentence: String {
            switch self {
            case .mainKindUnknown:
                "That wasn't logged, as Headfront can't tell which kind of pain you mean right now. If your watch has just restarted, "
                    + "unlock it once. Then ask again and say the kind, such as a headache."
            case .notSaved:
                "That wasn't logged. If your watch has just restarted, unlock it once and ask again. Otherwise, log it in Headfront."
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
        case probablyRepeated(MigraineEntry)
    }

    // RemoteLogging never sends the category "OnDevice", at any level: this says the person logged pain.
    // The watch sends no log today; the category keeps it so if it ever does.
    private static let onDeviceLogger = Logger(subsystem: "WatchSiriIntents", category: "OnDevice")

    // As long as the iPhone's: the process may have been started for this alone, with the log's file still
    // to open and its key to read.
    /// How long the watch's log is waited for before the entry is saved without a question.
    static let lookupLimit = Duration.seconds(3)

    @ConstructorInjected(Container.siriLogQueue) private var saves: SerialTaskQueue
    @ConstructorInjected(Container.pressureReportStore) private var reports: PressureReportStore
    @ConstructorInjected(Container.migraineLogStore) private var log: MigraineLogStore
    @ConstructorInjected(Container.migraineSender) private var sender: MigraineSender
    @ConstructorInjected(Container.recentEntries) private var recentEntries: RecentEntries
    @ConstructorInjected(Container.migraineLogClock) private var wallClock: WallClock
    @ConstructorInjected(Container.watchSiriIntentsClock) private var clock: AnyClock<Duration>

    /// Logs pain of `kind` starting now, and returns only once the watch's log holds it.
    ///
    /// - Parameters:
    ///   - kind: The kind of pain, or `nil` for the main kind in the iPhone's newest report, a migraine
    ///     before one arrives.
    ///   - locale: The language and region times are written for.
    ///   - calendar: The calendar and time zone times are told in.
    ///   - confirm: Asks the person the question it is given, when the entry probably repeats another;
    ///     returns when they say to log it, and throws when they don't.
    /// - Returns: What Siri says: what was logged, when it started and where to delete it.
    /// - Throws: ``Failure``, or what `confirm` throws; nothing is logged then.
    func log(
        _ kind: PainKind?,
        locale: Locale,
        calendar: Calendar,
        confirmingRepeat confirm: (_ question: String) async throws -> Void
    ) async throws -> String {
        let now = wallClock.now
        let entry = MigraineEntry(start: now, kind: try await kindToLog(kind))
        if case .probablyRepeated(let repeated) = try await save(entry, unlessRepeated: true) {
            let timeOfDay = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: calendar.timeZone)
            // Outside the queue, so a question no one answers holds up no other entry.
            try await confirm(repeated.repeatQuestion(timeOfDay))
            _ = try await save(entry, unlessRepeated: false)
        }
        let when = SpokenTime.phrase(entry.start, now: now, locale: locale, calendar: calendar)
        return "Logged \(entry.kind.nounPhrase) \(when). You can delete it in Headfront's History on your iPhone."
    }

    // A button in the Smart Stack can't ask, so it logs no repeat, and shows the entry it would have
    // repeated: the app, which a tap then opens, asks. That entry goes in the record, as one found in the
    // log alone may not be there, and the button reads nothing else.
    /// Logs pain of the person's main kind starting now, unless it probably repeats an entry logged on this
    /// watch, for the Smart Stack's button. ``RecentEntries`` then says what the button shows: the entry
    /// logged, the one it would have repeated, or that it wasn't saved.
    ///
    /// - Throws: ``Failure/mainKindUnknown`` when the report that names the kind can't be read, and
    ///   `CancellationError` when the task is cancelled before the save starts; nothing is logged then.
    func logMainKindUnlessRepeated() async throws {
        let entry = MigraineEntry(start: wallClock.now, kind: try await kindToLog(nil))
        do {
            if case .probablyRepeated(let repeated) = try await save(entry, unlessRepeated: true) {
                recentEntries.update(with: .logged(repeated), at: wallClock.now)
            }
        } catch Failure.notSaved {
            recentEntries.update(with: .failed(entry), at: wallClock.now)
        }
    }

    /// The kind said, or else the person's main kind.
    ///
    /// - Throws: ``Failure/mainKindUnknown`` when none was said and the report can't be read, rather than
    ///   logging a migraine for a person who may never have one.
    private func kindToLog(_ kind: PainKind?) async throws -> PainKind {
        if let kind { return kind }
        do {
            return try await reports.newest().execute()?.mainKind ?? .migraine
        } catch PressureReportStoreError.cannotRead {
            throw Failure.mainKindUnknown
        }
    }

    // The look and the save are one job, so of two requests at once the second finds the first's entry.
    // The queue runs a job to its end whatever its caller does, so the subject tells it that the intent was
    // cancelled, when no one hears an answer: nothing is saved after that, and a save under way goes on and
    // is answered for.
    /// Saves `entry` after every save asked for before it, unless `unlessRepeated` is `true` and it
    /// probably repeats an entry logged on this watch.
    ///
    /// - Throws: ``Failure/notSaved``, or `CancellationError` when the task is cancelled before the save
    ///   starts; nothing is saved then.
    private func save(_ entry: MigraineEntry, unlessRepeated: Bool) async throws -> Save {
        let cancelled = SingleValueSubject<Void>()
        return try await withTaskCancellationHandler {
            try await saves.enqueue { [self] in
                if unlessRepeated, let repeated = await newestRepeat(of: entry) {
                    return .probablyRepeated(repeated)
                }
                guard !cancelled.isCompleted else { throw CancellationError() }
                do {
                    try await sender.keep(entry).execute()
                } catch {
                    // Every error the log throws is payload-free, so it names the failure alone.
                    Self.onDeviceLogger.error("PainLogger: an entry wasn't saved: \(String(describing: error), privacy: .public)")
                    throw Failure.notSaved
                }
                recentEntries.update(with: .logged(entry), at: wallClock.now)
                return .made
            }
        } onCancel: {
            try? cancelled.send()
        }
    }

    // Both places, as neither holds every entry: the record is empty once the app is started again, and the
    // log drops an entry once the iPhone has it.
    /// The newest entry `entry` probably repeats, in the record of what was logged on this watch lately or
    /// in its log, or `nil`.
    private func newestRepeat(of entry: MigraineEntry) async -> MigraineEntry? {
        let logged = await RepeatLookup.newestRepeat(of: entry, in: log, within: Self.lookupLimit, clock: clock)
        return [recentEntries.newestRepeat(of: entry.kind, at: entry.start), logged]
            .compactMap(\.self)
            .max { $0.start < $1.start }
    }
}

extension Container {
    // Unique: it holds nothing of its own; the stores it uses are cached.
    /// Logs pain on the watch for Siri, Shortcuts and the Smart Stack's button.
    static let painLogger = Factory { PainLogger() }

    // Cached: one queue, or two requests at once could both look before either saved.
    /// The queue Siri's and the Smart Stack's saves to the watch's log run on, one at a time.
    static let siriLogQueue = Factory(scope: .cached) { SerialTaskQueue() }

    // Unique: a continuous clock holds nothing.
    /// The clock the look through the watch's log is limited with.
    static let watchSiriIntentsClock = Factory { AnyClock(ContinuousClock()) }
}
