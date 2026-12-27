import Afluent
import Clocks
import DependencyInjection
import Foundation
import MigraineLog
import MigrainePrediction
import MigraineRiskService
import os
import PressureHistory
import PressureUnits
import RiskWords

/// Siri's answer about the risk of the person's main kind of pain, in the home screen's words.
struct RiskAnswer: Sendable {
    // Never sent off the device (AGENTS.md, Logging).
    private static let onDeviceLogger = Logger(subsystem: "SiriIntents", category: "OnDevice")

    // One limit over the fill and the risk together, about as long as a person waits for Siri. The fill's
    // own (CurrentHourWeather.fillLimit) runs inside it, so a slow one leaves the risk the rest. The
    // service gives its last answer at once while nothing it reads has changed; otherwise it fits models
    // and may wait 10 seconds for the forecast, longer than this.
    /// How long the whole answer is waited for.
    static let limit = Duration.seconds(8)
    // As recent as the weather a risk is worked out from must be (_MigraineRiskService.freshness).
    /// How old a risk worked out earlier may be and still be told.
    static let oldestAge: TimeInterval = 3 * 60 * 60

    @ConstructorInjected(Container.migraineRiskService) private var riskService: MigraineRiskService
    @ConstructorInjected(Container.pressureHistoryStore) private var history: PressureHistoryStore
    @ConstructorInjected(Container.currentHourWeather) private var currentHour: CurrentHourWeather
    @ConstructorInjected(Container.mainPainKindPreference) private var mainKind: MainPainKindPreference
    @ConstructorInjected(Container.pressureUnitPreference) private var unit: PressureUnitPreference
    @ConstructorInjected(Container.migraineLogClock) private var wallClock: WallClock
    @ConstructorInjected(Container.siriIntentsClock) private var clock: AnyClock<Duration>

    // A risk whose forecast couldn't be read in time is one the service works out again each time it is
    // asked, so while the forecast hangs every answer runs out of time. The last risk worked out is then
    // the answer, with its age: what the wait started goes on, and is the last one the next time.
    /// What Siri says: the risk's level over the next 24 hours and one line on why, what the app needs
    /// before there is a risk, or that it is taking too long.
    ///
    /// When the history holds no weather of the current hour, it is filled first. When the risk isn't worked
    /// out within ``limit``, the answer is the last one worked out for the kind, no older than ``oldestAge``,
    /// saying how old it is unless it is from the current hour.
    ///
    /// - Parameter locale: The language and region the numbers are written for.
    /// - Throws: `CancellationError` when the task is cancelled.
    func sentence(locale: Locale) async throws -> String {
        let kind = mainKind.kind.category
        do {
            let assessments = try await assessment(at: wallClock.now).startAndWait(atMost: Self.limit, clock: clock)
            return Self.sentence(
                MigraineRiskLabel(assessments.assessment(of: kind), of: kind.kind, unit: unit.unit, locale: locale),
                age: nil
            )
        } catch is TimeoutError {
            let now = wallClock.now
            guard let last = riskService.lastRisk(of: kind), 0 ... Self.oldestAge ~= now.timeIntervalSince(last.workedOutAt) else {
                Self.onDeviceLogger.notice("RiskAnswer: the risk wasn't worked out in time")
                return "Working out your \(kind.kind.name) risk is taking longer than usual. Ask again in a moment, or open Headfront."
            }
            Self.onDeviceLogger.notice("RiskAnswer: the risk wasn't worked out in time, so the last one is told")
            return Self.sentence(
                MigraineRiskLabel(last.risk, of: kind.kind, unit: unit.unit, locale: locale),
                age: Self.age(of: last, now: now, locale: locale)
            )
        }
    }

    // One piece of work, which goes on past the limit as a whole, so a fill that comes late still ends in
    // a risk the service keeps.
    /// The risk of each kind at `now`, after a fill when the history lacks the weather of its hour.
    private func assessment(at now: Date) -> some AsynchronousUnitOfWork<RiskAssessments<PainKind.Category>> {
        let (riskService, history, currentHour) = (riskService, history, currentHour)
        return DeferredTask {
            if await !Self.holdsCurrentHour(history, now: now) {
                _ = try await currentHour.fill(until: now)
            }
            return try await riskService.assessment().execute()
        }
    }

    // A history that can't be read is no reason to fill it: the risk then says it couldn't be worked out.
    /// Whether `history` holds the weather of `now`'s hour; `true` too when it can't be read.
    private static func holdsCurrentHour(_ history: PressureHistoryStore, now: Date) async -> Bool {
        do {
            let readings = try await history.readings(in: DateInterval(start: CurrentHourWeather.hour(of: now), end: now)).execute()
            return CurrentHourWeather.isHeld(in: readings, now: now)
        } catch {
            onDeviceLogger.notice("RiskAnswer: the history couldn't be read: \(String(describing: error), privacy: .private)")
            return true
        }
    }

    // Rounded down, as a clock is read, and never "0 minutes", which one worked out just before the hour
    // turned would be.
    /// How long before `now` `last` was worked out, "42 minutes" or "2 hours", or `nil` in the same hour.
    private static func age(of last: WorkedOutRisk, now: Date, locale: Locale) -> String? {
        guard last.workedOutAt < CurrentHourWeather.hour(of: now) else { return nil }
        let age = Duration.seconds(max(60, now.timeIntervalSince(last.workedOutAt)))
        return age.formatted(
            .units(allowed: [.hours, .minutes], width: .wide, maximumUnitCount: 1, fractionalPart: .hide(rounded: .down)).locale(locale)
        )
    }

    // The summary rather than the label's sentence for VoiceOver: that one adds what the days share and
    // how sure the risk is, too much to take in by ear at once.
    /// `label` as Siri says it, worked out `age` ago, or just now when that is `nil`.
    private static func sentence(_ label: MigraineRiskLabel, age: String?) -> String {
        guard label.level != nil else { return label.accessibilityLabel }
        let opening = age.map { "This was worked out \($0) ago. \(label.title) for the 24 hours after that." }
            ?? "\(label.title) for the next 24 hours."
        return ([opening] + label.summary).joined(separator: " ")
    }
}

extension Container {
    // Unique: it holds nothing of its own; the risk service is cached.
    /// Siri's answer about the risk.
    static let riskAnswer = Factory { RiskAnswer() }
}
