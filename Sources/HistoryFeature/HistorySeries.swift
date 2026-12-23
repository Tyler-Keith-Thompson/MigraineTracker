import Foundation
import PressureTimelineModule

/// The one chart the history screen draws at a time: the weather's sea-level pressure, the
/// barometer's, the temperature, the relative humidity or the US Air Quality Index.
enum HistorySeries: CaseIterable, Hashable {
    /// The weather source's sea-level pressure, with the forecast after it.
    case pressure
    /// The barometer's pressure.
    case barometer
    /// The weather source's temperature.
    case temperature
    /// The weather source's relative humidity.
    case humidity
    /// The air quality source's US Air Quality Index.
    case airQuality

    /// The series' name, as its chip writes it: "Pressure", "Barometer", "Temperature", "Humidity",
    /// "Air".
    var title: String {
        switch self {
        case .pressure: "Pressure"
        case .barometer: "Barometer"
        case .temperature: "Temperature"
        case .humidity: "Humidity"
        case .airQuality: "Air"
        }
    }

    /// What picking the series shows, as VoiceOver says after its name.
    var hint: String {
        switch self {
        case .pressure: "Charts the weather's sea-level pressure"
        case .barometer: "Charts the barometer's pressure"
        case .temperature: "Charts the temperature"
        case .humidity: "Charts the relative humidity"
        case .airQuality: "Charts the US Air Quality Index"
        }
    }

    // The barometer's chip only where it has something to say: on a device with a barometer, which
    // says why its line is empty, or where readings synced from an iPhone fill it.
    /// The series a person can pick among for `charts`: every one but the barometer's on a device
    /// with no barometer of its own while the charts hold none of its readings.
    static func offered(in charts: PressureCharts, barometerIsOnThisDevice: Bool) -> [HistorySeries] {
        let showsBarometer = barometerIsOnThisDevice || !charts.barometerTimeline.segments.isEmpty
        return allCases.filter { $0 != .barometer || showsBarometer }
    }

    /// The series shown for the person's pick: the pick while `offered` holds it, the pressure
    /// otherwise.
    func resolved(among offered: [HistorySeries]) -> HistorySeries {
        offered.contains(self) ? self : .pressure
    }
}
