import BarometerService
import Clocks
import DependencyInjection
import Observation
import WeatherHistory

// A class on Container rather than state of the screen's: the tab bar makes the screen again each
// time it is picked, and the risk and the forecast took seconds and a request to have, so they are
// kept where the next screen finds them and show at once. The pressure is kept too: read again, its
// day's line arrived anew in an animating transaction and drew itself on at every return to the
// tab. Main actor, as the screen is: every change comes from its tasks or a tap.
/// What the home screen keeps between its appearances: the pressure last shown with the readings it
/// came from, the risks last shown, the forecast last read with the weather reading it was read for,
/// and whether the details show.
@MainActor
@Observable
public final class HomeModel {
    /// The risks and the offer of a notification.
    let risk: MigraineRiskModel
    /// The day the chart of all the weather draws, read only while the person tries it here.
    let weather = HomeWeatherModel()
    /// The forecast last read, or none.
    private(set) var forecast = HomeForecast.none
    // Here rather than in the screen's @State, so the details stay open or closed as the person left
    // them when the tab bar makes the screen again, and a view test reads the open details live.
    /// Whether the screen's details show.
    var showsDetails = false
    // Not observed: read only to decide whether to read the forecast again.
    @ObservationIgnored private var forecastReading: PressureReading?
    // Not observed: read only to decide whether a read is already under way for a reading.
    /// The forecast's read under way, with the weather reading it is for, or `nil` while none is.
    @ObservationIgnored private var forecastRead: (latest: PressureReading, task: Task<Void, Never>)?
    // Not observed: a screen reads it once, as it is made, for the state it starts in.
    /// The pressure the screen last showed, or what it was waiting for.
    @ObservationIgnored private(set) var pressure = HomeView.ViewState.waiting
    // Not observed: a screen reads it once, as its readings start, to resume from.
    /// The readings the pressure last shown came from, with the history's revision they hold, or
    /// `nil` before any.
    @ObservationIgnored private(set) var readings: RecentReadings?

    /// A model holding nothing yet.
    nonisolated public init() {
        risk = MigraineRiskModel()
    }

    /// Whether the forecast kept was read for `latest`, so it needn't be read again.
    ///
    /// - Parameter latest: The newest weather reading the screen shows.
    func holdsForecast(for latest: PressureReading) -> Bool {
        guard case .read = forecast else { return false }
        return forecastReading == latest
    }

    // A forecast that couldn't be read is kept as none, so the line goes, and read again on the
    // next appearance, as `holdsForecast(for:)` holds only one that was read.
    /// Keeps `pressure`, the state the screen shows now.
    func keep(_ pressure: HomeView.ViewState) {
        self.pressure = pressure
    }

    /// Keeps `readings`, those the pressure shown now came from.
    func keep(_ readings: RecentReadings) {
        self.readings = readings
    }

    // The read is held here rather than run in the screen's task, so every screen reading the
    // forecast for the same weather reading shares one request: the tab bar makes the screen again
    // while the last one's tasks still run, and both get the fill's newest reading. It runs to its
    // end even once the screen that started it goes, bounded by the forecast's timeout, so the next
    // screen shows what it read. A read for an older reading is cancelled, and what it read never
    // kept. Rejected: Afluent's shareFromCache, where the screen going away would cancel the read for
    // the one that stays, which would then keep no forecast.
    /// Reads the forecast for `latest` through `service` and keeps it, unless the forecast kept was
    /// read for it; a read for it already under way is awaited rather than started again.
    ///
    /// - Parameters:
    ///   - latest: The newest weather reading the screen shows.
    ///   - service: The forecast service the read goes through.
    ///   - clock: The clock the read's timeout runs on.
    func readForecast(for latest: PressureReading, from service: WeatherForecastService, clock: AnyClock<Duration>) async {
        guard !holdsForecast(for: latest) else { return }
        if let forecastRead, forecastRead.latest == latest {
            await forecastRead.task.value
            return
        }
        forecastRead?.task.cancel()
        // On the main actor, as the model is, so it starts only after it is held below.
        let task = Task {
            let read = await HomeForecast.reading(for: latest, from: service, clock: clock)
            guard !Task.isCancelled else { return }
            forecast = read
            forecastReading = latest
            forecastRead = nil
        }
        forecastRead = (latest, task)
        await task.value
    }
}

extension Container {
    // Cached: the model holds the last risks and forecast for every home screen made after it,
    // which is what makes returning to the tab instant.
    /// What the home screen keeps between its appearances.
    public static let homeModel = Factory(scope: .cached) { HomeModel() }
}
