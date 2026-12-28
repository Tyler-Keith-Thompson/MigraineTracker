import Foundation
import HealthTimelineModule

/// What one point of a weather line stands for on the chart of all the weather, by how long the chart
/// spans: past a week a day's average, past three months a week's.
///
/// Four lines each swinging once a day would fill a month's plot with their swings; their averages show
/// what the weeks did.
enum LineGrain: Equatable {
    /// A point as the history was read, an hour or less.
    case asRead
    /// A day's average.
    case day
    /// A week's average.
    case week

    // A week and a day, so a week in which the clocks change is still drawn by the hour. By the week from
    // where the sleep is a mark a week too, so all of the plot changes at once.
    /// The grain of a chart over `span`, without its forecast.
    init(of span: DateInterval) {
        self = switch span.duration {
        case ...(8 * 86_400): .asRead
        case ...HealthTimeline.longestDailySpan: .day
        default: .week
        }
    }

    /// How long a stretch is averaged, or nil for a line drawn as it was read.
    fileprivate var length: TimeInterval? {
        switch self {
        case .asRead: nil
        case .day: 86_400
        case .week: 7 * 86_400
        }
    }
}

extension WeatherSeries {
    // Days and weeks counted back from the newest value rather than the calendar's, whose last one is
    // cut short: an average of a few hours swings further than whole ones, and would set the line's low
    // or high. The first is cut short instead, and left out unless it is nearly whole.
    /// This series with its line drawn by `grain`: a point for each day or week up to the newest value,
    /// the average of what it holds, at the middle of it, the line breaking at one that holds nothing.
    /// The newest value and the forecast stay as they are.
    func averaged(by grain: LineGrain) -> WeatherSeries {
        let points = segments.flatMap(\.self)
        guard let length = grain.length, let first = points.first?.time, let last = points.last?.time else { return self }
        let stretches = Dictionary(grouping: points) { Int(last.timeIntervalSince($0.time) / length) }
        var runs: [[TimelineChart.Point]] = []
        var previous: Int?
        for (stretch, held) in stretches.sorted(by: { $0.key > $1.key }) {
            let start = last.addingTimeInterval(-Double(stretch + 1) * length)
            // The only one stays however short it is, or a series would have nothing to draw.
            guard stretch == 0 || first.timeIntervalSince(start) <= length / 10 else { continue }
            let times = held.map { $0.time.timeIntervalSince(start) }
            let point = TimelineChart.Point(time: start.addingTimeInterval(times.mean), value: held.map(\.value).mean)
            if previous == stretch + 1 {
                runs[runs.count - 1].append(point)
            } else {
                runs.append([point])
            }
            previous = stretch
        }
        return WeatherSeries(
            quantity: quantity, spokenName: spokenName, segments: runs, forecast: forecast, latest: latest,
            digits: digits, written: written, spokenValue: spokenValue, nothingToChart: nothingToChart
        )
    }
}

extension [Double] {
    /// The mean of these, of which there is one at least.
    fileprivate var mean: Double { reduce(0, +) / Double(count) }
}
