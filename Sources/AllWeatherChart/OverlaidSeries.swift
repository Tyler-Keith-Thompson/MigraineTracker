import DesignSystem
import SwiftUI

/// One of the series the chart of all the weather lays over each other: its name, its symbol and its
/// color, which the plot and the key under it share, so each reads apart by its symbol as well as its
/// color.
package enum OverlaidSeries: Hashable {
    /// One of the weather's lines.
    case weather(WeatherSeries.Quantity)
    /// The barometer's line, beside the pressure's.
    case barometer
    /// One kind of the person's Health data.
    case health(HealthSeries.Quantity)

    /// The series' name, as the key writes it: "Pressure", "Sleep".
    package var title: String {
        switch self {
        case .weather(let quantity): quantity.title
        case .barometer: "Barometer"
        case .health(let quantity): quantity.title
        }
    }

    /// The SF Symbol that stands for the series.
    package var symbolName: String {
        switch self {
        case .weather(.pressure): "gauge.with.dots.needle.33percent"
        // Not the SF Symbol "barometer", a dial as the pressure's is, which reads as the same at this size.
        case .barometer: "iphone"
        case .weather(.temperature): "thermometer.medium"
        case .weather(.humidity): "humidity"
        case .weather(.airQuality): "aqi.medium"
        case .health(.sleep): "bed.double.fill"
        case .health(.heartRateVariability): "waveform.path.ecg"
        }
    }

    /// The color of the series' line, bars or levels, and of its symbol.
    package var color: Color {
        switch self {
        case .weather(.pressure): .front
        case .barometer: .chartBarometer
        case .weather(.temperature): .chartTemperature
        case .weather(.humidity): .chartHumidity
        case .weather(.airQuality): .chartAirQuality
        case .health(.sleep): .chartSleep
        case .health(.heartRateVariability): .chartHeartRateVariability
        }
    }

    /// The accessibility identifier tests find the series' entry in the key by.
    package var identifier: String {
        switch self {
        case .weather(.pressure): "pressureKey"
        case .barometer: "barometerKey"
        case .weather(.temperature): "temperatureKey"
        case .weather(.humidity): "humidityKey"
        case .weather(.airQuality): "airQualityKey"
        case .health(.sleep): "sleepKey"
        case .health(.heartRateVariability): "heartRateVariabilityKey"
        }
    }
}

extension Set<OverlaidSeries> {
    /// Whether `series` is at full strength while these are brought forward: one of them, or any with none.
    func leavesAtFullStrength(_ series: OverlaidSeries) -> Bool {
        isEmpty || contains(series)
    }
}
