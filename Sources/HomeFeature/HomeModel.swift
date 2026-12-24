import BarometerService
import DependencyInjection
import Observation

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
    /// The forecast last read, or none.
    private(set) var forecast = HomeForecast.none
    // Here rather than in the screen's @State, so the details stay open or closed as the person left
    // them when the tab bar makes the screen again, and a view test reads the open details live.
    /// Whether the screen's details show.
    var showsDetails = false
    // Not observed: the screen reads it only to decide whether to read the forecast again.
    @ObservationIgnored private var forecastReading: PressureReading?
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

    /// Keeps `forecast`, read for `latest`.
    func keep(_ forecast: HomeForecast, readFor latest: PressureReading) {
        self.forecast = forecast
        forecastReading = latest
    }
}

extension Container {
    // Cached: the model holds the last risks and forecast for every home screen made after it,
    // which is what makes returning to the tab instant.
    /// What the home screen keeps between its appearances.
    public static let homeModel = Factory(scope: .cached) { HomeModel() }
}
