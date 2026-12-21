import BarometerService
import Foundation
import PressureHistory
import PressureUnits

extension PressureTimeline {
    // The hours the weather's line already holds are left to it: the hour in progress is the
    // weather source's estimate there, which the screen shows as the pressure now, and the forecast
    // of the same hour would draw a second point over it. Nor does the forecast take the bucket
    // holding now, or any before it, when the weather's line stops earlier (the fill hasn't run for
    // a while): the service answers from the hour holding now, and a moment holding a past time
    // must read as the past, where a migraine can be added. Buckets of the weather line's width,
    // an hour over the periods that show a forecast, as the moments the screen selects are.
    /// The forecast's line where the weather's line stops: the forecast's readings from the later of
    /// the bucket after `weather`'s last point (when it has one) and the bucket after the one
    /// holding `now`, to `end`, as a timeline of ``/BarometerService/PressureSource/forecast`` in
    /// `unit`.
    ///
    /// The line is cut as any timeline is (``init(entries:source:unit:)``): only readings of the
    /// forecast count, and the hours they start make its points.
    ///
    /// - Parameters:
    ///   - forecast: The forecast's readings, in any order; readings of other sources are passed over.
    ///   - weather: The weather source's line the forecast continues.
    ///   - now: The time now; no reading in the bucket of `weather`'s width that holds it, or before,
    ///     counts.
    ///   - end: The end of the time the line covers: a reading counts only when it starts before it.
    ///   - unit: The unit the points' pressures are in.
    /// - Complexity: O(*n* + *p* log *p*) for *n* readings and *p* points.
    public init(
        forecast: some Sequence<PressureReading>,
        continuing weather: PressureTimeline,
        after now: Date,
        through end: Date,
        unit: PressureUnit
    ) {
        let last: Point? = weather.segments.last?.points.last
        let afterWeather: Date = last.map { $0.time.addingTimeInterval(weather.bucketWidth) } ?? Date.distantPast
        let width = weather.bucketWidth
        let nowBucket = (now.timeIntervalSinceReferenceDate / width).rounded(.down)
        let afterNow = Date(timeIntervalSinceReferenceDate: (nowBucket + 1) * width)
        let start = max(afterWeather, afterNow)
        let shown = forecast.filter { start <= $0.timestamp && $0.timestamp < end }
        self.init(entries: shown.map(PressureHistoryEntry.reading), source: .forecast, unit: unit)
    }
}
