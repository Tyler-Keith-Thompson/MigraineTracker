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

/// The iPhone's side of the pressure the watch shows: a ``PressureReport`` of the history's weather
/// readings, the risk of the person's main kind of pain and the kind, sent as the session's context
/// each time the weather fill stores more, the person picks a unit or a main kind, or the risks are
/// worked out again.
@Mockable
public protocol PressureReportSender: Sendable {
    /// Sends the watch the report the history holds now, then again each time `stored` gives the
    /// readings a fill stored, the person picks a unit or a main kind, or `risks` gives a risk, until
    /// `stored` ends or the task is cancelled.
    ///
    /// Each report is made from the weather source's readings of the 25 hours before now, by the
    /// migraine log's clock, in the unit and with the main kind the person picked, with the level of
    /// the main kind's risk in the last risks `risks` gave: none before the first or when it had none
    /// to tell (before its model fits, or with no recent weather), and the level sent last when it
    /// couldn't be worked out. A pick of another main kind sends that kind's level. A report equal to
    /// the last one sent isn't sent again. With no weather reading in those hours nothing is sent, and
    /// a read or a send that fails is logged and tried again the next time, as is a send that finds no
    /// watch to send to, which isn't logged as a failure.
    ///
    /// Call it once, as the app launches, with a subscription made before it; it returns only when
    /// the subscription ends or the task is cancelled.
    ///
    /// - Parameters:
    ///   - stored: The readings each weather fill stores.
    ///   - risks: The risk of each kind of pain, as they are worked out; when it ends, the last risks
    ///     stay.
    func run(after stored: SubjectSubscription<[PressureReading]>, risks: AsyncStream<RiskAssessments<PainKind.Category>>) async
}

// The history is read again after each fill rather than the stored readings added up in memory: a
// fill stores a handful of hours, at most every 15 minutes while the app is in front, and the trend
// needs the day before them, which the history holds. The session's context keeps only the newest,
// so a report replaces the one before it on the way, and the watch reads the newest when it next
// activates, whether or not its app was running.
struct _PressureReportSender: PressureReportSender {
    private static let logger = Logger(subsystem: "WatchTransfer", category: "PressureReportSender")
    @ConstructorInjected(Container.watchSession) private var session: WatchSession
    @ConstructorInjected(Container.pressureHistoryStore) private var history: PressureHistoryStore
    @ConstructorInjected(Container.pressureUnitPreference) private var unitPreference: PressureUnitPreference
    @ConstructorInjected(Container.mainPainKindPreference) private var kindPreference: MainPainKindPreference
    @ConstructorInjected(Container.migraineLogClock) private var clock: WallClock

    // PressureTendency's three-hour change reaches back three hours and a half from the newest
    // reading, which is up to a fill's interval old; 25 hours, as the home screen reads, leaves room
    // for the history to be a day behind and still give the newest reading and its trend.
    /// How far back the history is read for a report.
    static let span: TimeInterval = 25 * 60 * 60

    // The picks are subscribed to before the history is first read, so a pick made meanwhile is in
    // that report or sends another. All of them come to one loop, which sends one report at a time,
    // so an older report can't replace a newer one on the way.
    func run(after stored: SubjectSubscription<[PressureReading]>, risks: AsyncStream<RiskAssessments<PainKind.Category>>) async {
        let unitPicks = unitPreference.unitUpdates()
        let kindPicks = kindPreference.kindUpdates()
        // One stream of picks of either, as merge takes three sequences at most.
        let picks = merge(unitPicks.map { _ in Cause.pick }, kindPicks.map { _ in Cause.pick })
        var sent: PressureReport?
        var risk = SentRisk()
        sent = await sendIfNew(after: sent, risk: risk)
        let fills = AsyncIteratorSequence(stored).materialize().map(Cause.init(fill:))
        do {
            for try await cause in merge(fills, picks, risks.map(Cause.risks)) {
                switch cause {
                case .fillsEnded: return
                case .risks(let assessments): risk.record(assessments)
                case .fill, .pick: break
                }
                sent = await sendIfNew(after: sent, risk: risk)
            }
        } catch {
            // The fills end as an event of their own and the picks and risks never throw, so only a
            // cancellation ends here.
            Self.logger.debug("Sending the watch reports was cancelled")
        }
    }

    // The main kind is read at each send, as the unit is, so a pick sends the new kind's level.
    /// Sends the report the history holds now, with the main kind's level in `risk`, unless it equals
    /// `sent`, the last one sent, and gives back the last one sent after it.
    private func sendIfNew(after sent: PressureReport?, risk: SentRisk) async -> PressureReport? {
        let now = clock.now
        let mainKind = kindPreference.kind
        let level = risk.level(of: mainKind.category)
        do {
            let readings = try await history.readings(in: DateInterval(start: now.addingTimeInterval(-Self.span), end: now)).execute()
            guard let report = PressureReport(readings: readings, unit: unitPreference.unit, risk: level, mainKind: mainKind),
                  report != sent else {
                return sent
            }
            try await session.updateApplicationContext(report.applicationContext).execute()
            return report
        } catch is CancellationError {
            Self.logger.debug("Sending the watch a report was cancelled")
        } catch let error as PressureHistoryError {
            // Payload-free, so it names the failure and carries no reading.
            Self.logger.error("Reading the history for the watch failed: \(String(describing: error), privacy: .public)")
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
        return sent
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

// A risk that couldn't be worked out says nothing of the risk, so the watch keeps the last level it
// was sent; no recent weather, or no model yet, means there is none to tell, and the watch shows
// none. Every kind's level is recorded as its risks arrive, not only the main kind's, so a pick of
// another main kind while the risks can't be worked out sends that kind's last level.
/// Each kind's level the reports are made with, from the last risks of it that could be worked out.
private struct SentRisk {
    private var last: [PainKind.Category: RiskLevel] = [:]

    /// Records the level of each kind in `assessments`, and of each kind recorded before: a kind
    /// whose risk couldn't be worked out keeps its level, and one with none to tell has none.
    mutating func record(_ assessments: RiskAssessments<PainKind.Category>) {
        for kind in Set(last.keys).union(assessments.byKind.keys) {
            let assessment = assessments.assessment(of: kind)
            if assessment != .unavailable {
                last[kind] = assessment.level
            }
        }
    }

    /// The level of `kind`'s risk for the next report: none before its first risk, the last one
    /// recorded when its risk couldn't be worked out, and its own otherwise.
    func level(of kind: PainKind.Category) -> RiskLevel? {
        last[kind]
    }
}

extension Container {
    // Unique: the sender holds nothing of its own; each run keeps the last report it sent.
    /// The iPhone's side of the pressure the watch shows.
    public static let pressureReportSender = Factory { _PressureReportSender() as PressureReportSender }
}
