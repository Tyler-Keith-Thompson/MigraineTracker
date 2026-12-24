import Afluent
import AirQualityHistory
import BarometerService
import DependencyInjection
import Foundation
import LocationService
import Mockable
import os
import PressureHistory
import Telemetry
import WeatherHistory

// The work throws `any Error` because Afluent's units of work aren't typed (AFLU-104); what it
// throws is always a PressureHistoryError, a WeatherHistoryError or, once cancelled,
// CancellationError.
/// Fills the pressure history with the weather source's hourly weather at the last known coarse
/// location, for every hour it lacks it: the sea-level pressure, with the rest of the hour's weather
/// as the reading's ``/BarometerService/PressureReading/conditions`` and the air quality source's air
/// at the hour as its ``/BarometerService/PressureReading/airQuality``.
///
/// Each weather reading stored carries the time of the fill as its
/// ``/BarometerService/PressureReading/retrievedAt``. The hour in progress is asked for like any
/// other, so the home screen shows the weather source's estimate of it, and its reading is
/// provisional (``/BarometerService/PressureReading/isProvisional``): it holds the hour only until
/// the hour ends, after which the next fill asks for the hour again, its air too, and stores the
/// answer beside it. Every reader then takes the later reading
/// (``/BarometerService/PressureReading/supersedes(_:)``), and compaction drops the provisional one;
/// the fill itself removes nothing, so a fill that fails or is cancelled loses no reading. An hour
/// with a settled reading, retrieved after the hour ended, or one kept before readings carried a time
/// of retrieval, is held for good.
///
/// Only a weather reading with conditions counts as the hour's weather reading. So the first fill,
/// when the history holds none from the last 90 days, goes back 90 days, asking again for the hours
/// it holds only the pressure for, which it kept before the app asked for more; compaction then
/// keeps the reading with conditions of the two. Until that fill succeeds, each one goes back the 90
/// days again. After that a fill looks at the last two days, and back to the newest weather reading
/// with conditions beyond them when they hold no weather reading at all. Each reading is stored
/// sealed, like the barometer's, with its source set to ``/BarometerService/PressureSource/weather``;
/// barometer readings are kept beside them and never count as the hour's weather reading.
///
/// The air quality has gaps of its own, asked for in one request at the same time as the weather:
/// the hours the fill asks the weather for, the hours of the window it looked at that hold the
/// weather but no air quality, and, while the last two days hold no air quality at all (as after the
/// app began asking for it, or after two days of the air quality source failing), every hour of the
/// 90 days before. Each reading the weather source gives carries its hour's air; each hour the
/// history holds the weather of without it gets one more reading, a copy of the weather's carrying
/// the air, which compaction keeps over the one it copies. An hour inside the request that the answer
/// leaves out, or gives no value for, carries an empty ``/BarometerService/AirQuality``, which
/// counts, so a place it models nothing for isn't asked about again. When the air quality source
/// gives nothing (it is offline, refuses or fails), the weather is stored without air quality, no
/// reading is stored for the air, and the next fill asks for the air alone again.
@Mockable
public protocol WeatherFill: Sendable {
    /// Fills the hours up to `now` that the history holds no weather reading with conditions for,
    /// and the air quality of those it holds the weather of without it, as work that runs when it is
    /// executed.
    ///
    /// The readings are stored all at once, after every request has answered, so a fill that fails
    /// leaves the history as it was, and the next one asks for the same hours again. A fill asked
    /// for while another runs shares that one's work, its result and its cancellation: cancelling
    /// any one of them cancels the run, and each throws `CancellationError`. A fill cancelled once
    /// it has begun storing finishes storing first. Each reading stored also goes to
    /// ``StoredWeatherReadings``, even when the fill was cancelled while storing it.
    ///
    /// - Parameter now: The time to fill up to; its hour is the last one asked for.
    /// - Returns: Work that yields what the fill did, and throws a `PressureHistoryError` when the
    ///   history couldn't be read or written, a `WeatherHistoryError` when the weather source gave
    ///   no readings, or `CancellationError` when it was cancelled; never an error of the air quality
    ///   source's.
    func fill(until now: Date) -> any AsynchronousUnitOfWork<WeatherFillResult>
}

struct _WeatherFill: WeatherFill {
    private static let logger = Logger(subsystem: "HistoryBackfill", category: "WeatherFill")
    // The run, the weather's requests and the air's, each a span and a duration, a failure counted
    // by its error's case: the air's too, though the fill goes on without it.
    private static let timing = StageTiming(subsystem: "HistoryBackfill", category: "WeatherFill")

    @ConstructorInjected(Container.pressureHistoryStore) private var historyStore: PressureHistoryStore
    @ConstructorInjected(Container.locationService) private var locationService: LocationService
    @ConstructorInjected(Container.weatherHistoryService) private var weatherHistory: WeatherHistoryService
    @ConstructorInjected(Container.airQualityHistoryService) private var airQualityHistory: AirQualityHistoryService
    @ConstructorInjected(Container.storedWeatherReadings) private var storedReadings: StoredWeatherReadings
    // Fills from the foreground and from background refresh can start together; sharing one run
    // keeps them from storing the same hours twice. The cache is keyed by the call site alone, not by
    // `now`, on purpose: a fill asked for with another `now` while one runs gets that one's result,
    // which is at most moments older. The entry is taken when a fill is asked for, so a fill asked
    // for while another runs is known to share it; it leaves when the run ends, fails or is
    // cancelled, even before it starts (Afluent 1.1.70, AFLU-105).
    private let inFlight = AUOWCache()

    /// How far back a fill looks for the hours it lacks once the history holds weather readings.
    static let recentSpan: TimeInterval = 2 * 24 * 3_600
    /// How far back the first fill goes.
    static let firstSpan: TimeInterval = 90 * 24 * 3_600

    func fill(until now: Date) -> any AsynchronousUnitOfWork<WeatherFillResult> {
        work(until: now).shareFromCache(inFlight, strategy: .cacheUntilCompletionOrCancellation)
    }

    /// The work of one run of the fill up to `now`.
    private func work(until now: Date) -> some AsynchronousUnitOfWork<WeatherFillResult> {
        let historyStore = historyStore
        let locationService = locationService
        let weatherHistory = weatherHistory
        let airQualityHistory = airQualityHistory
        let storedReadings = storedReadings
        return DeferredTask {
            try await Self.timing.measure("Filling the weather") {
                guard let place = try await locationService.lastKnownLocation().execute() else {
                    return WeatherFillResult.noLocation
                }
                let location = BarometerService::Coordinate(place)
                let window = try await FillWindow(until: now, in: historyStore)
                let gaps = WeatherGaps(in: window.interval, holding: window.held)
                let airGaps = AirQualityGaps(now: now, weatherGaps: gaps, held: window.weather, unread: window.unread)
                // Both at once, so a background refresh waits for the slower alone. The air's errors
                // end in its own fetch, so they can't fail the weather; a weather error cancels the air.
                async let fetchedWeather = Self.timing.measure("Requesting the weather") {
                    try await Self.weather(at: location, filling: gaps, now: now, from: weatherHistory)
                }
                async let fetchedAirQuality = Self.timing.measure("Requesting the air quality") {
                    try await Self.airQuality(at: location, asking: airGaps.requests, from: airQualityHistory)
                }
                let weather = try await fetchedWeather
                let answered = try await fetchedAirQuality
                let unreadWeather = try await window.unreadWeather(answeredBy: answered, at: now, in: historyStore)
                let retrieved = weather.map { (reading: PressureReading) in reading.retrieved(at: now) }
                let readings = retrieved.map { $0.carrying(answered[$0.timestamp.gmtHour]) }
                    + (window.weather + unreadWeather).addingAirQuality(from: answered)
                guard !readings.isEmpty else { return .filled(hours: 0) }
                try Task.checkCancellation()
                // Stored in a task the fill's cancellation doesn't reach: a save cancelled part way can
                // throw after the readings were kept, which would leave the feed, and the screens, not
                // knowing of hours the history holds. The save is short, even for a background
                // refresh whose time is running out.
                try await Task { try await historyStore.append(readings).execute() }.value
                storedReadings.send(readings)
                return .filled(hours: readings.count)
            }
        }
    }
}

extension _WeatherFill {
    /// The weather source's readings of every hour of `gaps` at `location`, as of `now`.
    ///
    /// - Throws: A `WeatherHistoryError` when the weather source gave no readings, or
    ///   `CancellationError` when the fill was cancelled.
    fileprivate static func weather(
        at location: BarometerService::Coordinate,
        filling gaps: WeatherGaps,
        now: Date,
        from service: WeatherHistoryService
    ) async throws -> [PressureReading] {
        var fetched: [PressureReading] = []
        for request in BackfillPlan(filling: gaps, now: now).requests {
            fetched += try await service.hourlyWeather(at: location, in: request.interval, from: request.endpoint).execute()
        }
        return fetched.filter { gaps.contains($0.timestamp) }
    }

    // The weather goes on without the air: it is what the app is for, and an hour stored without air
    // quality is asked for again, alone, by the next fill. The first request that fails ends the
    // asking, so a source that keeps failing costs a request a fill. A refusal or a malformed answer
    // would come back the same at every fill; logged so it shows.
    /// The air at each GMT hour of `requests` the air quality source answered at `location`: the
    /// answer's, or an empty air quality for an hour the answer leaves out; none for an hour of a
    /// request that failed or wasn't made.
    ///
    /// - Throws: `CancellationError` when the fill was cancelled; no other error.
    fileprivate static func airQuality(
        at location: BarometerService::Coordinate,
        asking requests: [DateInterval],
        from service: AirQualityHistoryService
    ) async throws -> [Int: AirQuality] {
        var answered: [Int: AirQuality] = [:]
        for interval in requests {
            do {
                let readings = try await service.hourlyAirQuality(at: location, in: interval).execute()
                // The service gives each hour once; keeping the first spares a trap if it ever didn't.
                let byHour = Dictionary(readings.map { ($0.timestamp.gmtHour, $0.airQuality) }) { first, _ in first }
                for hour in interval.hoursStartingWithin {
                    answered[hour] = byHour[hour] ?? AirQuality()
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                logger.notice("The air quality wasn't read: \(String(describing: error), privacy: .public)")
                timing.countFailure(of: "Requesting the air quality", error)
                return answered
            }
        }
        return answered
    }
}

/// The span a fill looks for missing hours in, when the weather readings with conditions that hold
/// their hour there were taken, and what else it knows of the air quality the history lacks.
private struct FillWindow {
    /// The span to fill.
    let interval: DateInterval
    /// When each weather reading with conditions that holds its hour in ``interval`` was taken.
    let held: [Date]
    /// The weather readings with conditions that hold their hour the fill read, in ``interval`` or
    /// before it.
    let weather: [PressureReading]
    /// The hours before the last two days that may hold the weather without the air, which the fill
    /// hasn't read; `nil` when it knows of none.
    let unread: DateInterval?

    // The last two days first, which the history holds weather readings for in all but the first
    // fill and after a long time away; only then the 90 days before, for the newest one there.
    // Reading the 90 days every time would decrypt every barometer reading in them, every fill.
    // A weather reading without conditions, kept before the app asked for them, is no reading here,
    // so the first fill after the app began asking goes back 90 days once and asks for those hours
    // again. Rejected: asking again only for the hours the fill would have looked at anyway, which
    // would leave the 90 days before the update without conditions for good; and a mark kept apart
    // from the history saying the hours were asked for again, which the history itself already
    // says. The air quality is no part of it: an hour with conditions is held whatever its air
    // (AirQualityGaps). A provisional reading holds its hour only while the hour is in progress, so
    // the hour is asked for once more after it ends; until then the fill asks for it no more than
    // for a held hour, rather than each fill asking again for an estimate minutes newer.
    /// The window of a fill up to `now`, read from `historyStore`.
    init(until now: Date, in historyStore: PressureHistoryStore) async throws {
        let recent = DateInterval(start: now.addingTimeInterval(-_WeatherFill.recentSpan), end: now)
        let recentReadings = try await historyStore.readings(in: recent).execute()
        let recentWeather = recentReadings.weatherWithConditions.holdingTheirHour(at: now)
        let earlier = DateInterval(start: now.addingTimeInterval(-_WeatherFill.firstSpan), end: recent.start)
        guard recentWeather.isEmpty else {
            interval = recent
            held = recentWeather.map(\.timestamp)
            weather = recentWeather
            // The weather of the last two days without any air quality: the app has only begun
            // asking for it, or the air quality source has failed for two days, so the 90 days
            // before may lack it too. They are read only once the source has answered for them,
            // so a source that keeps failing costs no read of them.
            unread = recentWeather.contains { $0.airQuality != nil } ? nil : earlier
            return
        }
        unread = nil
        // Weather readings in the last two days but none with conditions: the refill of the hours
        // kept before the app asked for them hasn't succeeded yet. It asks for the whole first span
        // without reading the 90 days, which would decrypt every barometer reading in them on every
        // fill until it does (each trigger while offline). Safe: the refill stores every hour at
        // once, after which the last two days hold readings with conditions.
        guard !recentReadings.holdsWeatherWithoutConditionsAlone else {
            interval = DateInterval(start: earlier.start, end: now)
            held = []
            weather = []
            return
        }
        weather = try await historyStore.readings(in: earlier).execute().weatherWithConditions.holdingTheirHour(at: now)
        let newest = weather.map(\.timestamp).max()
        interval = DateInterval(start: newest ?? earlier.start, end: now)
        held = newest.map { [$0] } ?? []
    }

    /// The weather readings with conditions that hold their hour at `now` in ``unread``, read from
    /// `historyStore` once `answered` holds the air of any of its hours; none otherwise.
    func unreadWeather(
        answeredBy answered: [Int: AirQuality],
        at now: Date,
        in historyStore: PressureHistoryStore
    ) async throws -> [PressureReading] {
        guard let unread, unread.hoursStartingWithin.contains(where: { answered[$0] != nil }) else { return [] }
        return try await historyStore.readings(in: unread).execute().weatherWithConditions.holdingTheirHour(at: now)
    }
}

extension [PressureReading] {
    /// These readings that are from the weather source and carry the hour's conditions.
    fileprivate var weatherWithConditions: [PressureReading] {
        filter { $0.source == .weather && $0.conditions != nil }
    }

    // Superseded readings go first, so a provisional reading whose hour a settled one holds lends the
    // hour none of its air: the hour lacks air when the reading that counts does.
    /// These readings without those superseded, less the provisional ones whose hour has ended by
    /// `now`: the readings that hold their hour.
    fileprivate func holdingTheirHour(at now: Date) -> [PressureReading] {
        removingSuperseded().filter { !$0.isProvisional || $0.endOfHour > now }
    }

    // Not merely "no reading that holds its hour": a provisional reading with conditions whose hour
    // has ended is no refill to finish, and the 90 days before say where the fill picks up.
    /// Whether these readings hold weather readings, but none with conditions.
    fileprivate var holdsWeatherWithoutConditionsAlone: Bool {
        contains { $0.source == .weather } && weatherWithConditions.isEmpty
    }
}

// The location service's coordinate and the barometer's are the same two numbers, each module
// keeping its own rather than one service importing the other; the fill, which uses both, maps one
// to the other, as the home screen does.
extension BarometerService::Coordinate {
    /// The point `coordinate` holds.
    fileprivate init(_ coordinate: LocationService::Coordinate) {
        self.init(latitude: coordinate.latitude, longitude: coordinate.longitude)
    }
}

extension Container {
    // Cached: the fill holds the work of a fill in flight, which every caller must share.
    /// The weather fill the app's triggers run.
    ///
    /// Tests register a `MockWeatherFill`, or resolve the real one with its seams mocked.
    public static let weatherFill = Factory(scope: .cached) { _WeatherFill() as WeatherFill }
}
