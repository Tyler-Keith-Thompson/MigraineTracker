import DesignSystem
import SwiftUI

/// One of the series the chart of all the weather lays over each other: its name, its symbol and its
/// color, which the plot and the key under it share, so each reads apart by its symbol as well as its
/// color.
enum OverlaidSeries: Hashable {
    /// One of the weather's lines.
    case weather(WeatherSeries.Quantity)
    /// One kind of the person's Health data.
    case health(HealthSeries.Quantity)

    /// The series' name, as the key writes it: "Pressure", "Sleep".
    var title: String {
        switch self {
        case .weather(let quantity): quantity.title
        case .health(let quantity): quantity.title
        }
    }

    /// The SF Symbol that stands for the series.
    var symbolName: String {
        switch self {
        case .weather(.pressure): "gauge.with.dots.needle.33percent"
        case .weather(.temperature): "thermometer.medium"
        case .weather(.humidity): "humidity"
        case .weather(.airQuality): "aqi.medium"
        case .health(.sleep): "bed.double.fill"
        case .health(.heartRateVariability): "waveform.path.ecg"
        }
    }

    /// The color of the series' line, bars or levels, and of its symbol.
    var color: Color {
        switch self {
        case .weather(.pressure): .front
        case .weather(.temperature): .chartTemperature
        case .weather(.humidity): .chartHumidity
        case .weather(.airQuality): .chartAirQuality
        case .health(.sleep): .chartSleep
        case .health(.heartRateVariability): .chartHeartRateVariability
        }
    }

    /// The accessibility identifier tests find the series' entry in the key by.
    var identifier: String {
        switch self {
        case .weather(.pressure): "pressureKey"
        case .weather(.temperature): "temperatureKey"
        case .weather(.humidity): "humidityKey"
        case .weather(.airQuality): "airQualityKey"
        case .health(.sleep): "sleepKey"
        case .health(.heartRateVariability): "heartRateVariabilityKey"
        }
    }
}
