import BarometerService
import PressureTimelineModule

// One place for the rule the header, the callout and VoiceOver share, as the pressure's is
// (`MomentCallout.reading(of:)`): a moment holds each condition's weather value and its forecast's,
// and only one of the two can have a value there, as a forecast's line starts after the weather's.
extension PressureMoment {
    /// The value of `condition` the screen shows at the moment: the forecast's in a moment still to
    /// come (``PressureMoment/isForecast``), the weather's otherwise; nil when the moment holds no
    /// line of it.
    func shownReading(of condition: ConditionTimeline.Condition) -> ConditionReading? {
        let source: PressureSource = isForecast ? .forecast : .weather
        return conditions.first { $0.condition == condition && $0.source == source }
    }
}
