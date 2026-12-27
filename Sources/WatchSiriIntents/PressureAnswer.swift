import Afluent
import DependencyInjection
import Foundation
import IntentSupport
import MigraineLog
import PressureUnits
import WatchTransfer

/// The answer to "What's the pressure?" on the watch, from the report the iPhone sent last.
struct PressureAnswer: Sendable {
    @ConstructorInjected(Container.pressureReportStore) private var reports: PressureReportStore
    @ConstructorInjected(Container.migraineLogClock) private var wallClock: WallClock

    /// What Siri says: the pressure in the person's unit, its trend and its change in three hours, after
    /// the weather's age once it is old; or why it can't say.
    ///
    /// - Parameter locale: The language and region numbers are written for.
    /// - Throws: `CancellationError` when the task is cancelled.
    func sentence(locale: Locale) async throws -> String {
        do {
            guard let report = try await reports.newest().execute() else { return ReportWords.missing }
            return SpokenPressure(unit: report.unit, locale: locale)
                .sentence(report.pressure, at: report.timestamp, threeHourChange: report.threeHourChange, now: wallClock.now)
        } catch PressureReportStoreError.cannotRead {
            return ReportWords.unreadable
        }
    }
}

extension Container {
    // Unique: it holds nothing of its own; the store it reads is cached.
    /// The pressure as Siri says it on the watch.
    static let pressureAnswer = Factory { PressureAnswer() }
}
