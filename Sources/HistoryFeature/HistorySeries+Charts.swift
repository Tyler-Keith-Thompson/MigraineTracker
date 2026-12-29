import AllWeatherChart
import BarometerService
import PressureTimelineModule

extension HistorySeries {
    /// Whether the series' chart draws `source`: the pressure and all the weather the weather's, the
    /// barometer its own.
    func charts(_ source: PressureSource) -> Bool {
        switch (self, source) {
        case (.allWeather, .weather), (.pressure, .weather), (.barometer, .barometer): true
        default: false
        }
    }

    /// Whether the series' chart draws `condition`.
    func charts(_ condition: ConditionTimeline.Condition) -> Bool {
        switch (self, condition) {
        case (.allWeather, _), (.temperature, .temperature), (.humidity, .relativeHumidity), (.airQuality, .usAirQualityIndex): true
        default: false
        }
    }
}
