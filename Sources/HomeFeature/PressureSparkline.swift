import BarometerService
import DesignSystem
import SwiftUI

// A shape to read at a glance rather than a chart to read values from: no axes, no labels, one line
// in the front blue over a soft fill of it fading to clear, the day before the newest weather reading
// solid and the forecast's day after it dashed, so the past and what is to come differ by more than
// their color. It draws itself on once as it appears, left to right, unless the person has asked to
// reduce motion. Hidden from VoiceOver: the trend and the forecast beside it say the same in words.
// Drawn in hectopascals whatever the person's unit, as every unit is a scale of them and the line's
// shape is the same.
// Paths rather than Swift Charts: a fill, a line and dashes with no axes are three shapes, plainer by hand.
// Rejected: the barometer's readings, which move with the phone's height, and axes, which would make
// a glance into a reading.
/// The weather's sea-level pressure over the day before the newest weather reading as a line over a
/// fading fill, going on dashed over the forecast's day after it.
struct PressureSparkline: View {
    /// A moment on the line.
    struct Point: Equatable, Identifiable {
        let time: Date
        /// The pressure in hectopascals.
        let pressure: Double
        var id: Date { time }
    }

    /// The weather's readings over the day up to the newest, oldest first.
    let recorded: [Point]
    /// The forecast's hours over the day after it, oldest first, starting at the newest reading so
    /// the dashes go on from the line.
    let forecast: [Point]
    /// The newest weather reading's point, the line's middle.
    let latest: Point
    /// Whether the line is drawn three quarters as tall, for a short screen.
    private var isShallow = false
    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 72

    /// How far either side of the newest weather reading the line reaches.
    static let span: TimeInterval = 24 * 60 * 60

    /// The line of `weather` up to `latest`, going on over `forecast`, or `nil` when the day before
    /// `latest` holds fewer than two readings to draw a line between.
    ///
    /// - Parameters:
    ///   - weather: The weather source's readings, in any order; an hour's estimate passed over once
    ///     its settled reading supersedes it.
    ///   - latest: The newest weather reading, the line's last recorded point.
    ///   - forecast: The forecast's readings at `latest`'s place; those of the day after it are drawn.
    init?(weather: [PressureReading], latest: PressureReading, forecast: [PressureReading]) {
        let start = latest.timestamp.addingTimeInterval(-Self.span)
        let end = latest.timestamp.addingTimeInterval(Self.span)
        let recorded = weather.removingSuperseded()
            .filter { $0.timestamp >= start && $0.timestamp <= latest.timestamp && $0.pressure.value.isFinite }
            .sorted { $0.timestamp < $1.timestamp }
            .map(Point.init)
        guard recorded.count >= 2, let last = recorded.last else { return nil }
        let ahead = forecast
            .filter { $0.timestamp > last.time && $0.timestamp <= end && $0.pressure.value.isFinite }
            .sorted { $0.timestamp < $1.timestamp }
            .map(Point.init)
        self.recorded = recorded
        self.latest = last
        self.forecast = ahead.isEmpty ? [] : [last] + ahead
    }

    var body: some View {
        GeometryReader { geometry in
            curve(in: geometry.size)
        }
        .frame(height: isShallow ? height * 0.75 : height)
        .accessibilityHidden(true)
    }

    /// The line, drawn three quarters as tall when `isShallow`.
    func shallow(_ isShallow: Bool) -> PressureSparkline {
        var line = self
        line.isShallow = isShallow
        return line
    }

    /// The area, the line and the forecast's dashes in `size`, the newest reading's dot on the line;
    /// the large curve of a regular width draws them too (PressureCurve).
    func curve(in size: CGSize) -> some View {
        let plot = plot(in: size)
        return ZStack(alignment: .topLeading) {
            plot.area(along: day, through: recorded.count - 1)
                .fill(LinearGradient(colors: [Color.front.opacity(0.28), Color.front.opacity(0)], startPoint: .top, endPoint: .bottom))
            plot.line(along: day, from: 0, through: recorded.count - 1)
                .stroke(Color.front, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            plot.line(along: day, from: recorded.count - 1, through: day.count - 1)
                .stroke(Color.front, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round, dash: [4, 5]))
            Circle()
                .fill(Color.front)
                .frame(width: dotSize, height: dotSize)
                .position(plot.position(of: latest))
        }
    }

    /// The recorded day and the forecast's after it as one series, the newest reading once, so the
    /// solid line and the dashes leave it along the same tangent.
    var day: [Point] {
        recorded + forecast.dropFirst()
    }

    // Fixed rather than scaled: the dot marks a point on a line whose height scales, not text.
    private let dotSize: CGFloat = 7

    /// The plot of the line's domains in `size`.
    private func plot(in size: CGSize) -> SparklinePlot {
        SparklinePlot(size: size, times: xDomain, pressures: yDomain)
    }

    // With a forecast, the recorded day takes the left half and the forecast's the right, so the
    // newest reading sits in the middle, where the dashes start; without one, the recorded day takes
    // the whole width rather than leave half of it empty, and an hour past it, so the newest
    // reading's dot isn't cut by the edge.
    var xDomain: ClosedRange<Date> {
        let end = latest.time.addingTimeInterval(forecast.isEmpty ? 60 * 60 : Self.span)
        return latest.time.addingTimeInterval(-Self.span) ... end
    }

    // At least 3 hPa from top to bottom, so a steady day draws a near-flat line rather than its
    // tenths of a hectopascal filling the height.
    var yDomain: ClosedRange<Double> {
        let pressures = (recorded + forecast).map(\.pressure)
        let low = pressures.min() ?? 0
        let high = pressures.max() ?? 0
        let middle = (low + high) / 2
        let half = max((high - low) / 2 * 1.15, 1.5)
        return middle - half ... middle + half
    }
}

extension PressureSparkline.Point {
    /// The point at `reading`'s time and pressure.
    fileprivate init(_ reading: PressureReading) {
        self.init(time: reading.timestamp, pressure: reading.pressure.converted(to: .hectopascals).value)
    }
}

// Shared with the contours behind the reading (IsobarContours), which follow the same day.
/// Where the line's points fall in a size, and the paths through them.
struct SparklinePlot {
    let size: CGSize
    let times: ClosedRange<Date>
    let pressures: ClosedRange<Double>

    /// Where `point` falls: its time across, its pressure up, the domain's top at the size's top.
    func position(of point: PressureSparkline.Point) -> CGPoint {
        let across = times.upperBound.timeIntervalSince(times.lowerBound)
        let up = pressures.upperBound - pressures.lowerBound
        let horizontal = across > 0 ? point.time.timeIntervalSince(times.lowerBound) / across : 0
        let vertical = up > 0 ? (pressures.upperBound - point.pressure) / up : 0.5
        return CGPoint(x: horizontal * size.width, y: vertical * size.height)
    }

    /// A smooth line through `points`, or an empty path for fewer than two.
    func line(through points: [PressureSparkline.Point]) -> Path {
        line(along: points, from: 0, through: points.count - 1)
    }

    /// The stretch of the smooth line through all of `points` from index `start` through `end`, its
    /// bends worked out from the whole series, so two stretches meeting at a point meet smoothly.
    func line(along points: [PressureSparkline.Point], from start: Int, through end: Int) -> Path {
        Path.smoothLine(through: points.map(position), from: start, through: end)
    }

    /// The stretch of the line along `points` from the first through index `end`, closed down to
    /// the size's bottom, for the fill under it.
    func area(along points: [PressureSparkline.Point], through end: Int) -> Path {
        let positions = points.map(position)
        guard positions.indices.contains(end), end > 0 else { return Path() }
        var path = Path.smoothLine(through: positions, from: 0, through: end)
        path.addLine(to: CGPoint(x: positions[end].x, y: size.height))
        path.addLine(to: CGPoint(x: positions[0].x, y: size.height))
        path.closeSubpath()
        return path
    }
}

extension Path {
    // A monotone cubic (Steffen's, as d3's curveMonotoneX draws): each point's tangent the smaller
    // of its two neighbouring slopes, flat where the line turns, and each control point a third of
    // its segment's width along it, so the line never overshoots a reading or doubles back in time
    // where readings are unevenly spaced, as the hourly forecast after a day's sparse readings is.
    // Rejected: Catmull-Rom's tangents, whose control points reach a sixth of the neighbours' span
    // past a short segment's end and drew a hook there.
    /// The stretch from index `start` through `end` of a smooth line through `points`, in order of
    /// their x, or an empty path when the stretch holds fewer than two points.
    static func smoothLine(through points: [CGPoint], from start: Int, through end: Int) -> Path {
        var path = Path()
        guard start >= 0, end < points.count, start < end else { return path }
        let tangents = monotoneTangents(of: points)
        path.move(to: points[start])
        for index in start + 1 ... end {
            let previous = points[index - 1]
            let current = points[index]
            let third = (current.x - previous.x) / 3
            path.addCurve(
                to: current,
                control1: CGPoint(x: previous.x + third, y: previous.y + tangents[index - 1] * third),
                control2: CGPoint(x: current.x - third, y: current.y - tangents[index] * third)
            )
        }
        return path
    }

    /// Each point's slope on the monotone line through `points`.
    private static func monotoneTangents(of points: [CGPoint]) -> [CGFloat] {
        guard points.count > 1 else { return points.map { _ in 0 } }
        let widths = zip(points, points.dropFirst()).map { $1.x - $0.x }
        let slopes = zip(zip(points, points.dropFirst()), widths).map { pair, width in
            width > 0 ? (pair.1.y - pair.0.y) / width : 0
        }
        let inner = (1 ..< points.count - 1).map { index in
            interiorTangent(slopes: (slopes[index - 1], slopes[index]), widths: (widths[index - 1], widths[index]))
        }
        let first = endTangent(slope: slopes[0], neighbour: inner.first ?? slopes[0])
        let last = endTangent(slope: slopes[slopes.count - 1], neighbour: inner.last ?? slopes[slopes.count - 1])
        return points.count == 2 ? [slopes[0], slopes[0]] : [first] + inner + [last]
    }

    private static func interiorTangent(slopes: (CGFloat, CGFloat), widths: (CGFloat, CGFloat)) -> CGFloat {
        guard slopes.0 * slopes.1 > 0, widths.0 + widths.1 > 0 else { return 0 }
        let weighted = (slopes.0 * widths.1 + slopes.1 * widths.0) / (widths.0 + widths.1)
        let sign: CGFloat = slopes.0 > 0 ? 1 : -1
        return sign * min(abs(slopes.0), abs(slopes.1), abs(weighted) / 2) * 2
    }

    // The end's tangent the one that makes its segment's curve bend once, held to the segment's
    // own direction so it never turns back at the edge.
    private static func endTangent(slope: CGFloat, neighbour: CGFloat) -> CGFloat {
        let tangent = (3 * slope - neighbour) / 2
        return tangent * slope > 0 ? tangent : 0
    }
}

// Drawn on from the leading edge as the line arrives, as a transition so it plays once, when the
// line first shows, and only in a transaction that animates: a screen made again with the line
// already there, or a still image, shows it whole.
extension AnyTransition {
    /// The line uncovered from its leading edge to its trailing one.
    static var drawOn: AnyTransition {
        .modifier(active: Uncovered(fraction: 0), identity: Uncovered(fraction: 1))
    }
}

/// A view masked to its leading `fraction`.
private struct Uncovered: ViewModifier {
    /// How much of the width shows, from 0 to 1.
    let fraction: CGFloat

    func body(content: Content) -> some View {
        content.mask(alignment: .leading) {
            Rectangle().scaleEffect(x: fraction, y: 1, anchor: .leading)
        }
    }
}
