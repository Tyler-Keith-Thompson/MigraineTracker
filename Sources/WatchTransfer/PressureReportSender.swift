import Afluent
import AsyncAlgorithms
import BarometerService
import DependencyInjection
import Foundation
import MigraineLog
import MigrainePrediction
import Mockable
import os
import PressureHistory
import PressureUnits
import Synchronization

/// The iPhone's side of the pressure the watch shows: a ``PressureReport`` of the history's weather
/// readings, the risk of the person's main kind of pain and the kind, sent as the session's context
/// each time the weather fill stores more, the person picks a unit or a main kind, or the risks are
/// worked out again.
///
/// Each report is made from the weather source's readings of the 25 hours before now, by the migraine
/// log's clock, in the unit and with the main kind the person picked, with the level of the main
/// kind's risk in the last risks given: none when it had none to tell (before its model fits, or with no
/// recent weather), and the level sent last when it couldn't be worked out. Until a launch has worked a
/// kind's risk out, its level is the one in the last context of an earlier launch, when that was of the
/// same kind. It carries the time it is sent. A report that equals the last one sent but for that time
/// isn't sent again.
///
/// A report also goes to the watch face with priority, once the risks have been given for the first
/// time, when it changes what the complications show, or brings newer weather than they show once theirs
/// is more than three hours old, as long as a complication is on the face and the system's daily budget
/// lasts. Without either the context alone carries it, and the next cause to send looks again.
///
/// The reports are made and sent one at a time, whoever asks for them, so an older one never takes the
/// place of a newer one.
@Mockable
public protocol PressureReportSender: Sendable {
    /// Sends the watch the report the history holds now, then again each time `stored` gives the
    /// readings a fill stored, the person picks a unit or a main kind, or `risks` gives a risk, until
    /// `stored` ends or the task is cancelled.
    ///
    /// A pick of another main kind sends that kind's level. With no weather reading in the hours read
    /// nothing is sent, and a read or a send that fails is logged and tried again the next time, as is
    /// a send that finds no watch to send to, which isn't logged as a failure.
    ///
    /// Call it once, as the app launches, with a subscription made before it; it returns only when
    /// the subscription ends or the task is cancelled.
    ///
    /// - Parameters:
    ///   - stored: The readings each weather fill stores.
    ///   - risks: The risk of each kind of pain, as they are worked out; when it ends, the last risks
    ///     stay.
    func run(after stored: SubjectSubscription<[PressureReading]>, risks: AsyncStream<RiskAssessments<PainKind.Category>>) async

    /// Runs `assessment`, then sends the watch the report the history holds now with the risks it
    /// gives, unless it was sent already, as work that runs when it is executed; for a background
    /// refresh, which mustn't tell the system it is done before the report has left.
    ///
    /// - Parameter assessment: Works out the risk of each kind of pain.
    /// - Returns: Work that ends once the session has the report, or it was logged why it hasn't, and
    ///   throws what `assessment` throws, when nothing is sent, or `CancellationError` when it was
    ///   cancelled.
    func send(after assessment: any AsynchronousUnitOfWork<RiskAssessments<PainKind.Category>>) -> any AsynchronousUnitOfWork<Void>

    /// The report the history holds now, as sent now, for an answer to the watch, as work that runs
    /// when it is executed. Unless it was sent already it goes out as any other does too, so an
    /// answer that doesn't arrive loses nothing.
    ///
    /// - Returns: Work that yields the report, or `nil` when the history holds no weather reading in the
    ///   hours read or couldn't be read, and throws `CancellationError` alone, when it was cancelled.
    func newestReport() -> any AsynchronousUnitOfWork<PressureReport?>
}

// The history is read again after each fill rather than the stored readings added up in memory: a
// fill stores a handful of hours, at most every 15 minutes while the app is in front, and the trend
// needs the day before them, which the history holds. The session's context keeps only the newest,
// so a report replaces the one before it on the way, and the watch reads the newest when it next
// activates, whether or not its app was running.
//
// A queue rather than an actor: a report is made and sent across several awaits, and an actor would
// let a second one start at each and overtake the first.
struct _PressureReportSender: PressureReportSender {
    private static let logger = Logger(subsystem: "WatchTransfer", category: "PressureReportSender")
    @ConstructorInjected(Container.watchSession) private var session: WatchSession
    @ConstructorInjected(Container.pressureHistoryStore) private var history: PressureHistoryStore
    @ConstructorInjected(Container.pressureUnitPreference) private var unitPreference: PressureUnitPreference
    @ConstructorInjected(Container.mainPainKindPreference) private var kindPreference: MainPainKindPreference
    @ConstructorInjected(Container.migraineLogClock) private var clock: WallClock
    private let reports = SerialTaskQueue()
    private let sent = SentReports()

    // PressureTendency's three-hour change reaches back three hours and a half from the newest
    // reading, which is up to a fill's interval old; 25 hours, as the home screen reads, leaves room
    // for the history to be a day behind and still give the newest reading and its trend.
    /// How far back the history is read for a report.
    static let span: TimeInterval = 25 * 60 * 60

    // The picks are subscribed to before the history is first read, so a pick made meanwhile is in
    // that report or sends another.
    func run(after stored: SubjectSubscription<[PressureReading]>, risks: AsyncStream<RiskAssessments<PainKind.Category>>) async {
        let unitPicks = unitPreference.unitUpdates()
        let kindPicks = kindPreference.kindUpdates()
        // One stream of picks of either, as merge takes three sequences at most.
        let picks = merge(unitPicks.map { _ in Cause.pick }, kindPicks.map { _ in Cause.pick })
        let fills = AsyncIteratorSequence(stored).materialize().map(Cause.init(fill:))
        do {
            _ = try await newestReport().execute()
            for try await cause in merge(fills, picks, risks.map(Cause.risks)) {
                switch cause {
                case .fillsEnded: return
                case .risks(let assessments): sent.record(assessments)
                case .fill, .pick: break
                }
                _ = try await newestReport().execute()
            }
        } catch {
            // The fills end as an event of their own, the picks and risks never throw, and a report
            // that fails is logged, so only a cancellation ends here.
            Self.logger.debug("Sending the watch reports was cancelled")
        }
    }

    func send(after assessment: any AsynchronousUnitOfWork<RiskAssessments<PainKind.Category>>) -> any AsynchronousUnitOfWork<Void> {
        let sender = self
        return DeferredTask {
            sender.sent.record(try await assessment.execute())
            _ = try await sender.newestReport().execute()
        }
    }

    // The queue's jobs run in the queue's own task, which no caller's cancellation reaches, and one waits
    // for its turn behind a report the session never takes. So the work is built before it is queued and
    // cancelled from the caller's cancellation handler, and its report comes back through a subject,
    // whose wait ends with the caller's cancellation: awaiting the queue itself would hold a cancelled
    // background refresh until every job before its own had ended. A job cancelled before its turn does
    // nothing when it comes.
    func newestReport() -> any AsynchronousUnitOfWork<PressureReport?> {
        let sender = self
        return DeferredTask {
            let work = DeferredTask { try await sender.sendIfNew() }
            let result = SingleValueSubject<PressureReport?>()
            return try await withTaskCancellationHandler {
                sender.reports.enqueueWithoutWaiting { await work.finish(result) }
                return try await result.execute()
            } onCancel: {
                work.cancel()
            }
        }
    }

    // The reports are compared before they are stamped, so the time alone never makes one new. The face
    // is looked at even when the context has the report: the risks may have been given, or a budget
    // that had run out come back, since it was sent.
    /// Sends the report the history holds now unless it equals the last one sent, pushes it to the
    /// watch face when it changes that, and gives it back; called in a job of the queue.
    ///
    /// - Throws: `CancellationError` alone; every failure is logged.
    private func sendIfNew() async throws -> PressureReport? {
        let now = clock.now
        // Read before the launch's first report is made, which it gives the risk, and takes its place.
        let knowsLastLaunch = try await succeeds {
            guard !sent.knowsLastLaunch else { return }
            let context = try await session.sentApplicationContext().execute()
            sent.recordLastLaunch(try? PressureReport(applicationContext: context))
        }
        guard let report = try await report(at: now) else { return nil }
        let stamped = report.sent(at: now)
        // A session that couldn't say what it sent last couldn't take a report either, and one sent
        // without knowing could take the risk off the watch. The next cause to send reads it again.
        guard knowsLastLaunch else { return stamped }
        _ = try await succeeds {
            if report != sent.last {
                try await session.updateApplicationContext(stamped.applicationContext).execute()
                sent.record(report)
            }
            if sent.hasRisks, stamped.changesComplications(showing: sent.face, at: now),
               try await session.remainingComplicationTransfers().execute() > 0 {
                // A push that fails once it is queued isn't pushed again: the context carries the same
                // report, which the watch reads when its app next runs.
                try await session.transferCurrentComplicationUserInfo(stamped.applicationContext).execute()
                sent.recordFace(report)
            }
        }
        return stamped
    }

    /// Whether `step`, which calls the session, ended without failing; a failure is logged.
    private func succeeds(_ step: () async throws -> Void) async throws(CancellationError) -> Bool {
        do {
            try await step()
            return true
        } catch let error as CancellationError {
            throw error
        } catch WatchSessionError.counterpartUnavailable, WatchSessionError.unsupported {
            // No watch to send to (none paired, its app not installed, or a device such as an iPad
            // that can't pair one) is an ordinary state, so it stays below the level remote logging
            // sends. The report isn't recorded as sent, so a watch that becomes available gets it at
            // the next fill, pick or risk.
            Self.logger.debug("No watch to send a report to")
        } catch let error as WatchSessionError {
            Self.logger.error("Sending the watch a report failed: \(String(describing: error), privacy: .public)")
        } catch {
            // Nothing else is thrown, but an error of unknown shape could carry a value.
            Self.logger.error("Sending the watch a report failed: \(String(describing: error), privacy: .private)")
        }
        return false
    }

    // The main kind is read at each report, as the unit is, so a pick sends the new kind's level.
    /// The report the history holds at `now`, with the main kind's level in the last risks, or `nil`
    /// when it holds no weather reading or couldn't be read, which is logged.
    private func report(at now: Date) async throws(CancellationError) -> PressureReport? {
        let mainKind = kindPreference.kind
        do {
            let readings = try await history.readings(in: DateInterval(start: now.addingTimeInterval(-Self.span), end: now)).execute()
            return PressureReport(readings: readings, unit: unitPreference.unit, risk: sent.level(of: mainKind.category), mainKind: mainKind)
        } catch let error as CancellationError {
            throw error
        } catch let error as PressureHistoryError {
            // Payload-free, so it names the failure and carries no reading.
            Self.logger.error("Reading the history for the watch failed: \(String(describing: error), privacy: .public)")
        } catch {
            // Nothing else is thrown, but an error of unknown shape could carry a value.
            Self.logger.error("Reading the history for the watch failed: \(String(describing: error), privacy: .private)")
        }
        return nil
    }
}

extension AsynchronousUnitOfWork {
    /// Runs the work and tells `result` what came of it, unless no one waits for it any more.
    fileprivate func finish(_ result: SingleValueSubject<Success>) async {
        // Refused once the caller was cancelled, which completed the subject.
        do {
            let success = try await execute()
            try? result.send(success)
        } catch {
            try? result.send(error: error)
        }
    }
}

/// What sends the watch the report again.
private enum Cause: Equatable, Sendable {
    /// A fill stored readings.
    case fill
    /// The person picked a unit or a main kind.
    case pick
    /// The risks were worked out again.
    case risks(RiskAssessments<PainKind.Category>)
    /// The fills ended, which ends the sending.
    case fillsEnded

    /// The cause an event of the fills is: a fill for each one, and the end for their end, whether
    /// they finished or failed.
    init(fill event: AsyncSequences.Event<[PressureReading]>) {
        switch event {
        case .element: self = .fill
        case .complete, .failure: self = .fillsEnded
        }
    }
}

// A Mutex rather than an actor: every call is a short read or write, and the queue already orders the
// reports; only the risks are recorded from outside it.
/// What the iPhone last sent the watch, and the risks the next report is made with.
private final class SentReports: Sendable {
    private struct State {
        var last: PressureReport?
        var face = Face.unknown
        var risk = SentRisk()
    }

    // The face as the last launch left it is taken to show the last context that launch sent: the
    // system keeps that one, so nothing of the person's is written to know it, and a launch doesn't
    // spend the budget to push what the face shows already. It is wrong only when the budget had run
    // out, until the weather's next change.
    /// What the complications show.
    private enum Face {
        /// The last launch's context not yet read from the session.
        case unknown
        /// The report pushed last, or `nil` when none is known of.
        case shows(PressureReport?)
    }

    private let state = Mutex(State())

    /// The last report the session took as its context this launch.
    var last: PressureReport? { state.withLock { $0.last } }

    /// Whether what an earlier launch sent last has been recorded.
    var knowsLastLaunch: Bool {
        state.withLock { if case .unknown = $0.face { false } else { true } }
    }

    /// The report the complications show, or `nil` when none is known of.
    var face: PressureReport? {
        state.withLock { if case .shows(let report) = $0.face { report } else { nil } }
    }

    // Each launch sends a report at once, moments before its first risks are worked out. Its level is
    // then the last launch's, or none when that one's main kind was another, so pushed, it could take the
    // risk off the face until they are, and spend the day's budget twice where one push with the new
    // risk does.
    /// Whether any risks have been recorded.
    var hasRisks: Bool { state.withLock { $0.risk.isRecorded } }

    /// The level of `kind`'s risk for the next report, as ``SentRisk/level(of:)`` gives it.
    func level(of kind: PainKind.Category) -> RiskLevel? {
        state.withLock { $0.risk.level(of: kind) }
    }

    /// Records `report` as the last one the session took as its context.
    func record(_ report: PressureReport) {
        state.withLock { $0.last = report }
    }

    /// Records `report`, the last an earlier launch sent or `nil` when it sent none that reads, as the
    /// one the complications show and the one whose level stands until a risk is recorded.
    func recordLastLaunch(_ report: PressureReport?) {
        state.withLock {
            $0.face = .shows(report)
            $0.risk.lastLaunch = report
        }
    }

    /// Records `report` as the one the complications show.
    func recordFace(_ report: PressureReport?) {
        state.withLock { $0.face = .shows(report) }
    }

    /// Records the level of each kind in `assessments`, as ``SentRisk/record(_:)`` does.
    func record(_ assessments: RiskAssessments<PainKind.Category>) {
        state.withLock { $0.risk.record(assessments) }
    }
}

// A risk that couldn't be worked out says nothing of the risk, so the watch keeps the last level it
// was sent; no recent weather, or no model yet, means there is none to tell, and the watch shows
// none. Every kind's level is recorded as its risks arrive, not only the main kind's, so a pick of
// another main kind while the risks can't be worked out sends that kind's last level.
//
// The watch also keeps the level an earlier launch sent it, and the next report replaces that, so until
// this launch has a kind's risk, the level of the last report stands: the watch may have launched the
// app only to ask for the report.
/// Each kind's level the reports are made with, from the last risks of it that could be worked out.
private struct SentRisk {
    /// The last report an earlier launch sent, if it is known.
    var lastLaunch: PressureReport?
    /// The level of each kind whose risk was recorded, `nil` when there was none to tell.
    private var last: [PainKind.Category: RiskLevel?] = [:]
    /// The kinds in the last risks, or `nil` before any that could be read.
    private var assessed: Set<PainKind.Category>?
    /// Whether any risks were recorded, those that couldn't be worked out included.
    private(set) var isRecorded = false

    /// Records the level of each kind in `assessments`, and of each kind recorded before: a kind
    /// whose risk couldn't be worked out keeps its level, and one with none to tell has none.
    mutating func record(_ assessments: RiskAssessments<PainKind.Category>) {
        isRecorded = true
        if case .assessed(let byKind) = assessments {
            assessed = Set(byKind.keys)
        }
        for kind in Set(last.keys).union(assessments.byKind.keys) {
            let assessment = assessments.assessment(of: kind)
            if assessment != .unavailable {
                last[kind] = assessment.level
            }
        }
    }

    /// The level of `kind`'s risk for the next report: the last one recorded, none when there was none
    /// to tell, and before its first risk the last launch's, if that was `kind`'s.
    func level(of kind: PainKind.Category) -> RiskLevel? {
        if let recorded = last[kind] {
            return recorded
        }
        // Risks without the kind mean the log holds none of it, so there is none to tell.
        if let assessed, !assessed.contains(kind) {
            return nil
        }
        return lastLaunch?.mainKind.category == kind ? lastLaunch?.risk : nil
    }
}

extension Container {
    // Cached: the app's loop, its background refresh and the answers to the watch send through one, which
    // knows what was sent last.
    /// The iPhone's side of the pressure the watch shows.
    public static let pressureReportSender = Factory(scope: .cached) { _PressureReportSender() as PressureReportSender }
}
