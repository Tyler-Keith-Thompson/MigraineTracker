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
/// readings, the migraine risk and the person's main kind of pain, sent as the session's context each
/// time the weather fill stores more, the person picks a unit or a main kind, or the risk is worked out
/// again.
@Mockable
public protocol PressureReportSender: Sendable {
    /// Sends the watch the report the history holds now, then again each time `stored` gives the
    /// readings a fill stored, the person picks a unit or a main kind, or `risks` gives a risk, until
    /// `stored` ends or the task is cancelled.
    ///
    /// Each report is made from the weather source's readings of the 25 hours before now, by the
    /// migraine log's clock, in the unit and with the main kind the person picked, with the level of
    /// the last risk `risks`
    /// gave, none before the first or when it had none to tell (before the model fits, or with no
    /// recent weather); a risk that couldn't be worked out leaves the level as it was. A report equal
    /// to the last one sent isn't sent again. With no weather reading in those hours nothing is sent,
    /// and a read or a send that fails is logged and tried again the next time.
    ///
    /// Call it once, as the app launches, with a subscription made before it; it returns only when
    /// the subscription ends or the task is cancelled.
    ///
    /// - Parameters:
    ///   - stored: The readings each weather fill stores.
    ///   - risks: The migraine risks, as they are worked out; when it ends, the last level stays.
    func run(after stored: SubjectSubscription<[PressureReading]>, risks: AsyncStream<RiskAssessment>) async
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
    func run(after stored: SubjectSubscription<[PressureReading]>, risks: AsyncStream<RiskAssessment>) async {
        let unitPicks = unitPreference.unitUpdates()
        let kindPicks = kindPreference.kindUpdates()
        // One stream of picks of either, as merge takes three sequences at most.
        let picks = merge(unitPicks.map { _ in Cause.pick }, kindPicks.map { _ in Cause.pick })
        var sent: PressureReport?
        var risk: RiskLevel?
        sent = await sendIfNew(after: sent, risk: risk)
        let fills = AsyncIteratorSequence(stored).materialize().map(Cause.init(fill:))
        do {
            for try await cause in merge(fills, picks, risks.compactMap(Cause.init(assessment:))) {
                switch cause {
                case .fillsEnded: return
                case .risk(let level): risk = level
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

    /// Sends the report the history holds now, with `risk`, unless it equals `sent`, the last one
    /// sent, and gives back the last one sent after it.
    private func sendIfNew(after sent: PressureReport?, risk: RiskLevel?) async -> PressureReport? {
        let now = clock.now
        do {
            let readings = try await history.readings(in: DateInterval(start: now.addingTimeInterval(-Self.span), end: now)).execute()
            guard let report = PressureReport(readings: readings, unit: unitPreference.unit, risk: risk, mainKind: kindPreference.kind),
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
    /// A risk was worked out, of this level, or none to tell.
    case risk(RiskLevel?)
    /// The fills ended, which ends the sending.
    case fillsEnded

    // A risk that couldn't be worked out says nothing of the risk, so the watch keeps the last one it
    // was sent; no recent weather, or no model yet, means there is none to tell, and the watch shows
    // none.
    /// The cause a risk worked out is: its level, none when there was none to tell, and no cause
    /// when it couldn't be worked out.
    init?(assessment: RiskAssessment) {
        guard assessment != .unavailable else { return nil }
        self = .risk(assessment.level)
    }

    /// The cause an event of the fills is: a fill for each one, and the end for their end, whether
    /// they finished or failed.
    init(fill event: AsyncSequences.Event<[PressureReading]>) {
        switch event {
        case .element: self = .fill
        case .complete, .failure: self = .fillsEnded
        }
    }
}

extension Container {
    // Unique: the sender holds nothing of its own; each run keeps the last report it sent.
    /// The iPhone's side of the pressure the watch shows.
    public static let pressureReportSender = Factory { _PressureReportSender() as PressureReportSender }
}
