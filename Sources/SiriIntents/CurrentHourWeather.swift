import Afluent
import BarometerService
import Clocks
import DependencyInjection
import Foundation
import HistoryBackfill
import os

/// The weather of the current hour, which the history may lack when the app hasn't run for some hours,
/// as nothing else fills it while it is suspended.
struct CurrentHourWeather: Sendable {
    // Never sent off the device (AGENTS.md, Logging).
    private static let onDeviceLogger = Logger(subsystem: "SiriIntents", category: "OnDevice")

    /// How long a fill is waited for.
    static let fillLimit = Duration.seconds(4)

    @ConstructorInjected(Container.weatherFill) private var weatherFill: WeatherFill
    @ConstructorInjected(Container.siriIntentsClock) private var clock: AnyClock<Duration>

    // The weather source's hours start on the hour of UTC.
    /// The whole hour `now` falls in.
    static func hour(of now: Date) -> Date {
        Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 3_600).rounded(.down) * 3_600)
    }

    // Whenever it was retrieved: a fill asks for no hour the history holds until it ends.
    /// Whether `readings` hold the weather of `now`'s hour.
    static func isHeld(in readings: [PressureReading], now: Date) -> Bool {
        readings.contains { $0.source == .weather && $0.timestamp >= hour(of: now) }
    }

    // A fill that fails or runs late leaves the answer to what the history holds.
    /// Fills the history up to `now`, waiting at most ``fillLimit``; a fill that takes longer goes on.
    ///
    /// - Returns: What the fill did, or `nil` when it failed or took longer.
    /// - Throws: `CancellationError` when the task is cancelled.
    func fill(until now: Date) async throws -> WeatherFillResult? {
        do {
            return try await weatherFill.fill(until: now).startAndWait(atMost: Self.fillLimit, clock: clock)
        } catch {
            try Task.checkCancellation()
            Self.onDeviceLogger.info("CurrentHourWeather: answering without a fill: \(String(describing: error), privacy: .private)")
            return nil
        }
    }
}

extension Container {
    // Unique: it holds nothing of its own; the fill it uses is cached.
    /// The weather of the current hour, for Siri's answers.
    static let currentHourWeather = Factory { CurrentHourWeather() }
}
