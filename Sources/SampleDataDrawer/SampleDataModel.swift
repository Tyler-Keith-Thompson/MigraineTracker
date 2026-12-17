import Afluent
import DependencyInjection
import Foundation
import MigraineLog
import Observation
import os
import PressureHistory
import SampleData

// The jobs live here rather than in the view's `.task`, so closing the drawer or collapsing the
// section doesn't cancel one halfway, which would leave readings without their migraines or a
// cleared history beside a full log. Each runs in a task nobody cancels, so it ends only when its
// writes do. Main actor, as the drawer and its views are: `status` changes there, and the writes
// themselves run in the stores.
/// What the Sample Data entries are doing: seeding the history and the migraine log with a
/// ``/SampleData/SampleWeek``, clearing both, or neither, and how the last job ended.
///
/// The plugin holds one, so its jobs outlive any view that shows them.
@MainActor
@Observable
final class SampleDataModel {
    private static let logger = Logger(subsystem: "SampleDataDrawer", category: "SampleDataModel")

    // Fixed, so every seeding draws the same noise and migraine times; only `now` moves the week.
    /// The seed every week is drawn from.
    nonisolated static let seed: UInt64 = 13

    /// What the model is doing, or how its last job ended.
    private(set) var status = SampleDataStatus.idle

    @ConstructorInjected(Container.pressureHistoryStore) @ObservationIgnored private var history: PressureHistoryStore
    @ConstructorInjected(Container.migraineLogStore) @ObservationIgnored private var migraineLog: MigraineLogStore
    @ConstructorInjected(Container.migraineLogClock) @ObservationIgnored private var clock: WallClock
    /// The job under way, if any.
    @ObservationIgnored private var job: Task<Void, Never>?

    /// Starts keeping a ``/SampleData/SampleWeek`` ending at the clock's time, unless a job is
    /// already under way.
    ///
    /// Every reading goes into the history and every migraine into the log, each with an identifier
    /// of its own. The history is then compacted, so seeding over readings already kept leaves at
    /// most one of each source's a minute. ``status`` is ``SampleDataStatus/seeding`` until it ends,
    /// then ``SampleDataStatus/seeded(readings:migraines:)`` or ``SampleDataStatus/seedingFailed``.
    ///
    /// - Returns: The job under way: this one, or the one already running, which this call leaves
    ///   alone.
    @discardableResult
    func seed() -> Task<Void, Never> {
        start(.seeding) { [history, migraineLog, clock] in
            let week = try await Self.keepWeek(history: history, migraineLog: migraineLog, now: clock.now).execute()
            return .seeded(readings: week.readings.count, migraines: week.migraineStarts.count)
        } failed: {
            Self.logger.error("Seeding a sample week failed: \(String(describing: $0), privacy: .public)")
            return .seedingFailed
        }
    }

    /// Starts removing every reading from the history and every migraine from the log, unless a
    /// job is already under way.
    ///
    /// The history is cleared first; when it can't be, the log is left as it was. ``status`` is
    /// ``SampleDataStatus/clearing`` until it ends, then ``SampleDataStatus/cleared`` or
    /// ``SampleDataStatus/clearingFailed``.
    ///
    /// - Returns: The job under way: this one, or the one already running, which this call leaves
    ///   alone.
    @discardableResult
    func clear() -> Task<Void, Never> {
        start(.clearing) { [history, migraineLog] in
            try await history.removeAll().execute()
            try await migraineLog.removeAll().execute()
            return .cleared
        } failed: {
            Self.logger.error("Clearing the history and log failed: \(String(describing: $0), privacy: .public)")
            return .clearingFailed
        }
    }

    /// Runs `work` as the job, showing `working` until it ends, unless a job is already under way.
    private func start(
        _ working: SampleDataStatus,
        _ work: @escaping @MainActor () async throws -> SampleDataStatus,
        failed: @escaping @MainActor (any Error) -> SampleDataStatus
    ) -> Task<Void, Never> {
        if let job {
            return job
        }
        status = working
        let job = Task {
            do {
                status = try await work()
            } catch {
                status = failed(error)
            }
            self.job = nil
        }
        self.job = job
        return job
    }

    /// Work that keeps a week ending at `now` in `history` and `migraineLog`, then compacts the
    /// history, and yields the week.
    private nonisolated static func keepWeek(
        history: PressureHistoryStore,
        migraineLog: MigraineLogStore,
        now: Date
    ) -> some AsynchronousUnitOfWork<SampleWeek> {
        DeferredTask {
            let week = SampleWeek(endingAt: now, seed: seed)
            try await history.append(week.readings).execute()
            for start in week.migraineStarts {
                try await migraineLog.append(MigraineEntry(start: start)).execute()
            }
            _ = try await history.compact(now: now).execute()
            return week
        }
    }
}

/// What the Sample Data entries are doing, or how their last job ended.
enum SampleDataStatus: Hashable {
    case idle
    case seeding
    case seeded(readings: Int, migraines: Int)
    case seedingFailed
    case clearing
    case cleared
    case clearingFailed

    /// The status line.
    var summary: String {
        switch self {
        case .idle: "Nothing done yet"
        case .seeding: "Seeding…"
        case .seeded(let readings, let migraines): "Seeded \(readings) readings and \(migraines) migraines"
        case .seedingFailed: "Seeding failed"
        case .clearing: "Clearing…"
        case .cleared: "History and migraines cleared"
        case .clearingFailed: "Clearing failed"
        }
    }

    /// Whether a job is under way.
    var isWorking: Bool {
        self == .seeding || self == .clearing
    }
}
