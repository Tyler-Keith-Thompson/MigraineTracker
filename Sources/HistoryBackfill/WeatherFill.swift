import Afluent
import BarometerService
import DependencyInjection
import Foundation
import LocationService
import Mockable
import PressureHistory
import WeatherHistory

// The work throws `any Error` because Afluent's units of work aren't typed (AFLU-104); what it
// throws is always a PressureHistoryError, a WeatherHistoryError or, once cancelled,
// CancellationError.
/// Fills the pressure history with the weather source's hourly weather at the last known coarse
/// location, for every hour it lacks it: the sea-level pressure, with the rest of the hour's weather
/// as the reading's ``/BarometerService/PressureReading/conditions``.
///
/// Only a weather reading with conditions counts as the hour's weather reading. So the first fill,
/// when the history holds none from the last 90 days, goes back 90 days, asking again for the hours
/// it holds only the pressure for, which it kept before the app asked for more; compaction then
/// keeps the reading with conditions of the two. Until that fill succeeds, each one goes back the 90
/// days again. After that a fill looks at the last two days, and back to the newest weather reading
/// with conditions beyond them when they hold no weather reading at all. Each reading
/// is stored sealed, like the barometer's, with its source set to
/// ``/BarometerService/PressureSource/weather``; barometer readings are kept beside them and never
/// count as the hour's weather reading.
@Mockable
public protocol WeatherFill: Sendable {
    /// Fills the hours up to `now` that the history holds no weather reading with conditions for,
    /// as work that runs when it is executed.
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
    ///   no readings, or `CancellationError` when it was cancelled.
    func fill(until now: Date) -> any AsynchronousUnitOfWork<WeatherFillResult>
}

struct _WeatherFill: WeatherFill {
    @ConstructorInjected(Container.pressureHistoryStore) private var historyStore: PressureHistoryStore
    @ConstructorInjected(Container.locationService) private var locationService: LocationService
    @ConstructorInjected(Container.weatherHistoryService) private var weatherHistory: WeatherHistoryService
    @ConstructorInjected(Container.storedWeatherReadings) private var storedReadings: StoredWeatherReadings
    // Fills from the foreground and from background refresh can start together; sharing one run
    // keeps them from storing the same hours twice. A fill asked for with another `now` while one
    // runs gets that one's result, which is at most moments older.
    private let inFlight = InFlightFill()

    /// How far back a fill looks for the hours it lacks once the history holds weather readings.
    static let recentSpan: TimeInterval = 2 * 24 * 3_600
    /// How far back the first fill goes.
    static let firstSpan: TimeInterval = 90 * 24 * 3_600

    func fill(until now: Date) -> any AsynchronousUnitOfWork<WeatherFillResult> {
        let inFlight = inFlight
        let run = inFlight.join { work(until: now) }
        return DeferredTask {
            defer { inFlight.end(run) }
            return try await run.work.execute()
        }
    }

    /// The work of one run of the fill up to `now`.
    private func work(until now: Date) -> some AsynchronousUnitOfWork<WeatherFillResult> {
        let historyStore = historyStore
        let locationService = locationService
        let weatherHistory = weatherHistory
        let storedReadings = storedReadings
        return DeferredTask {
            guard let place = try await locationService.lastKnownLocation().execute() else {
                return WeatherFillResult.noLocation
            }
            let location = BarometerService::Coordinate(place)
            let window = try await FillWindow(until: now, in: historyStore)
            let gaps = WeatherGaps(in: window.interval, holding: window.held)
            var fetched: [PressureReading] = []
            for request in BackfillPlan(filling: gaps, now: now).requests {
                fetched += try await weatherHistory.hourlyWeather(at: location, in: request.interval, from: request.endpoint).execute()
            }
            let readings = fetched.filter { gaps.contains($0.timestamp) }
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

/// The span a fill looks for missing hours in, and when the weather readings with conditions it
/// already holds there were taken.
private struct FillWindow {
    /// The span to fill.
    let interval: DateInterval
    /// When each weather reading with conditions the history holds in ``interval`` was taken.
    let held: [Date]

    // The last two days first, which the history holds weather readings for in all but the first
    // fill and after a long time away; only then the 90 days before, for the newest one there.
    // Reading the 90 days every time would decrypt every barometer reading in them, every fill.
    // A weather reading without conditions, kept before the app asked for them, is no reading here,
    // so the first fill after the app began asking goes back 90 days once and asks for those hours
    // again. Rejected: asking again only for the hours the fill would have looked at anyway, which
    // would leave the 90 days before the update without conditions for good; and a mark kept apart
    // from the history saying the hours were asked for again, which the history itself already
    // says.
    /// The window of a fill up to `now`, read from `historyStore`.
    init(until now: Date, in historyStore: PressureHistoryStore) async throws {
        let recent = DateInterval(start: now.addingTimeInterval(-_WeatherFill.recentSpan), end: now)
        let recentReadings = try await historyStore.readings(in: recent).execute()
        let recentWeather = recentReadings.weatherTimestamps
        guard recentWeather.isEmpty else {
            interval = recent
            held = recentWeather
            return
        }
        let earlier = DateInterval(start: now.addingTimeInterval(-_WeatherFill.firstSpan), end: recent.start)
        // Weather readings in the last two days but none with conditions: the refill of the hours
        // kept before the app asked for them hasn't succeeded yet. It asks for the whole first span
        // without reading the 90 days, which would decrypt every barometer reading in them on every
        // fill until it does (each trigger while offline). Safe: the refill stores every hour at
        // once, after which the last two days hold readings with conditions.
        guard !recentReadings.holdsWeather else {
            interval = DateInterval(start: earlier.start, end: now)
            held = []
            return
        }
        let newest = try await historyStore.readings(in: earlier).execute().weatherTimestamps.max()
        interval = DateInterval(start: newest ?? earlier.start, end: now)
        held = newest.map { [$0] } ?? []
    }
}

extension [PressureReading] {
    /// When each of these readings from the weather source that carries the hour's conditions was
    /// taken.
    fileprivate var weatherTimestamps: [Date] {
        filter { $0.source == .weather && $0.conditions != nil }.map(\.timestamp)
    }

    /// Whether any of these readings is from the weather source, with its conditions or without.
    fileprivate var holdsWeather: Bool {
        contains { $0.source == .weather }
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
