import BarometerService
import PressureTrend

extension HomeView {
    /// What the screen shows: a case for each state it can be in.
    enum ViewState: Equatable {
        /// No reading yet, from the barometer or the history.
        case waiting
        /// A pressure to show, with the trend at its time and the weather readings of the day before
        /// it, which its sparkline draws.
        case reading(ShownPressure, PressureTendency, weather: [PressureReading])
        /// The barometer gives no reading (the device has none, such as an iPad) and the history
        /// holds no weather reading yet, which the weather fill brings.
        case waitingForWeather
        /// Motion access is off and the history holds no weather reading.
        case notAuthorized

        // A device with no barometer says nothing of it, as with a weather reading
        // (ShownPressure.barometerEnded): the weather's pressure is its whole answer, and the fill
        // that brings it is under way.
        /// The weather source's reading the screen shows, or `nil` while it shows none.
        var weather: PressureReading? {
            guard case .reading(let shown, _, _) = self else { return nil }
            return shown.weather
        }

        /// The state `update` puts the screen in.
        init(_ update: LiveReadings.Update) {
            switch update {
            case .reading(let shown, let tendency, let weather): self = .reading(shown, tendency, weather: weather)
            case .ended(.unavailable): self = .waitingForWeather
            case .ended(.notAuthorized): self = .notAuthorized
            }
        }
    }
}
