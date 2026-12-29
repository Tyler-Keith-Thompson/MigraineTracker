import BarometerService
import PressureTimelineModule

// One place for the rule the header, the callout and VoiceOver share, as the pressure's is
// (`MomentCallout.reading(of:)`): a moment holds each condition's weather value and its forecast's,
// and only one of the two can have a value there, as a forecast's line starts after the weather's.
extension PressureMoment {
    /// The value of `condition` the screen shows at the moment: the forecast's in a moment still to
    /// come (``PressureMoment/isForecast``), the weather's otherwise; nil when the moment holds no
    /// line of it.
    package func shownReading(of condition: ConditionTimeline.Condition) -> ConditionReading? {
        let source: PressureSource = isForecast ? .forecast : .weather
        return conditions.first { $0.condition == condition && $0.source == source }
    }

    /// The sea-level pressure the screen shows at the moment: the forecast's in a moment still to
    /// come, the weather's otherwise; nil when the moment holds no line of it.
    package var shownPressure: Reading? {
        let source: PressureSource = isForecast ? .forecast : .weather
        return readings.first { $0.source == source }
    }

    /// The value of the condition a line of all the weather measures, as ``shownReading(of:)-(ConditionTimeline.Condition)``
    /// gives it; nil for the pressure's.
    package func shownReading(of quantity: WeatherSeries.Quantity) -> ConditionReading? {
        conditions.first { quantity.draws($0.condition) }.flatMap { shownReading(of: $0.condition) }
    }
}
