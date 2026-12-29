import AllWeatherChart
import Foundation
import OptionalFeatures
import PressureTimelineModule

/// The one chart the history screen draws at a time: the weather's sea-level pressure, the
/// barometer's, the temperature, the relative humidity or the US Air Quality Index, or, while the
/// person tries it (``/OptionalFeatures/OptionalFeature/allWeatherChart``), the weather's four and
/// the person's sleep and heart rate variability over each other.
enum HistorySeries: CaseIterable, Hashable {
    /// The weather's pressure, temperature and humidity and the air quality index together.
    case allWeather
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

    /// The series' name, as its chip writes it: "All weather", "Pressure", "Barometer", "Temperature", "Humidity", "Air".
    var title: String {
        switch self {
        case .allWeather: "All weather"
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
        case .allWeather: "Charts pressure, temperature, humidity and air quality together"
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
    /// with no barometer of its own while the charts hold none of its readings, and all the weather's
    /// only while `optionalFeatures` holds it.
    static func offered(
        in charts: PressureCharts,
        barometerIsOnThisDevice: Bool,
        optionalFeatures: Set<OptionalFeature>
    ) -> [HistorySeries] {
        let showsBarometer = barometerIsOnThisDevice || !charts.barometerTimeline.segments.isEmpty
        return allCases.filter { series in
            switch series {
            case .allWeather: optionalFeatures.contains(.allWeatherChart)
            case .barometer: showsBarometer
            case .pressure, .temperature, .humidity, .airQuality: true
            }
        }
    }

    /// The series the screen opens on: all the weather while `optionalFeatures` holds it, the
    /// pressure otherwise.
    static func first(with optionalFeatures: Set<OptionalFeature>) -> HistorySeries {
        optionalFeatures.contains(.allWeatherChart) ? .allWeather : .pressure
    }

    /// The series shown for the person's pick: the pick while `offered` holds it, the pressure
    /// otherwise.
    func resolved(among offered: [HistorySeries]) -> HistorySeries {
        offered.contains(self) ? self : .pressure
    }
}
