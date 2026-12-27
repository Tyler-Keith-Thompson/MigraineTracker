import Afluent
import DependencyInjection
import Foundation
import IntentSupport
import MigraineLog
import MigrainePrediction
import RiskWords
import WatchTransfer

/// The answer to "What's my migraine risk?" on the watch, from the report the iPhone sent last.
struct RiskAnswer: Sendable {
    @ConstructorInjected(Container.pressureReportStore) private var reports: PressureReportStore
    @ConstructorInjected(Container.migraineLogClock) private var wallClock: WallClock

    /// What Siri says: the level of the main kind's risk, after the weather's age once it is old; or why
    /// it can't say.
    ///
    /// - Throws: `CancellationError` when the task is cancelled.
    func sentence() async throws -> String {
        do {
            guard let report = try await reports.newest().execute() else { return ReportWords.missing }
            guard let risk = report.risk else {
                return "There's no \(report.mainKind.name) risk to tell yet. Headfront on your iPhone says what it still needs."
            }
            let title = risk.title(of: report.mainKind)
            // The iPhone worked the risk out for the day after its weather, not the day after now.
            return WeatherAge.sentence(report.timestamp, now: wallClock.now)
                .map { "\($0) \(title) for the 24 hours after that." } ?? "\(title) for the next 24 hours."
        } catch PressureReportStoreError.cannotRead {
            return ReportWords.unreadable
        }
    }
}

extension Container {
    // Unique: it holds nothing of its own; the store it reads is cached.
    /// The risk as Siri says it on the watch.
    static let riskAnswer = Factory { RiskAnswer() }
}
