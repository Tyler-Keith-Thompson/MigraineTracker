import BarometerService
import Foundation
import PressureHistory

extension ConditionTimeline {
    // Cut as the pressure's forecast line is (PressureTimeline(forecast:continuing:after:through:unit:)),
    // for its reasons: the hours the weather's line holds are left to it, and the bucket holding now,
    // and any before it, to the past. Each condition's line continues itself, but a history line never
    // passes the bucket holding now, so the forecast in practice starts after that bucket and a
    // condition whose line stopped earlier keeps those hours as a gap.
    /// The forecast's line of `weather`'s condition where `weather` stops: the forecast's readings
    /// from the later of the bucket after `weather`'s last point (when it has one) and the bucket
    /// after the one holding `now`, to `end`, as a timeline of
    /// ``/BarometerService/PressureSource/forecast`` in `weather`'s unit.
    ///
    /// The line is cut as any condition's is (``init(entries:condition:)``): only readings of the
    /// forecast that carry the condition count, and the hours they start make its points.
    ///
    /// - Parameters:
    ///   - forecast: The forecast's readings, in any order; readings of other sources are passed over.
    ///   - weather: The weather source's line of the condition the forecast continues.
    ///   - now: The time now; no reading in the bucket of `weather`'s width that holds it, or before,
    ///     counts.
    ///   - end: The end of the time the line covers: a reading counts only when it starts before it.
    /// - Complexity: O(*n* + *p* log *p*) for *n* readings and *p* points.
    public init(
        forecast: some Sequence<PressureReading>,
        continuing weather: ConditionTimeline,
        after now: Date,
        through end: Date
    ) {
        let last: Point? = weather.segments.last?.points.last
        let afterWeather: Date = last.map { $0.time.addingTimeInterval(weather.bucketWidth) } ?? Date.distantPast
        let width = weather.bucketWidth
        let nowBucket = (now.timeIntervalSinceReferenceDate / width).rounded(.down)
        let afterNow = Date(timeIntervalSinceReferenceDate: (nowBucket + 1) * width)
        let start = max(afterWeather, afterNow)
        let shown = forecast.filter { start <= $0.timestamp && $0.timestamp < end }
        self.init(entries: shown.map(PressureHistoryEntry.reading), condition: weather.condition, source: .forecast)
    }
}
