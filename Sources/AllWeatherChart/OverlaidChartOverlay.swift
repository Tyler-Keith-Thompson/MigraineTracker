import DesignSystem
import SwiftUI

/// What stands over the plot of all the weather: each series' symbol in its color at the end of its line,
/// in a column past the plot's trailing edge, moved apart where two lines end together; a solid upright
/// line at the moment selected with a dot on each line it crosses; and, while one series alone is
/// brought forward, its own lowest and highest values at the ends of its span.
struct OverlaidChartOverlay: View {
    /// What the plot draws and where.
    let plot: OverlaidPlot
    /// The plot's frame in this view.
    let frame: CGRect
    /// How wide the column of symbols is.
    let column: CGFloat
    /// The series brought forward, or empty while all are at full strength.
    let forward: Set<OverlaidSeries>
    /// The figures of the one series brought forward, or nil with none or several.
    let extremes: Extremes?
    /// The stretch of time the moment selected covers, or nil while none is.
    let moment: DateInterval?
    /// When each entry marked on the plot started.
    let marked: [Date]
    // With the largest style, which grows least, as the plot's height does.
    @ScaledMetric(relativeTo: .largeTitle) private var symbolSize: CGFloat = 15
    private let dotSize: CGFloat = 9
    private let hairline: CGFloat = 1
    /// From one symbol's middle to the next's at the least, in symbols.
    private static let symbolPitch: CGFloat = 1.35
    private static let ruleWidth: CGFloat = 2
    /// From the middle of an entry's line, 2 points wide, to the middle of the moment's, a point of the
    /// plot between them.
    static let markClearance: CGFloat = 1 + 1 + ruleWidth / 2

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let extremes, let series = forward.first {
                figures(extremes, across: plot.figureHeights(of: series), color: series.color)
            }
            if let ruleTime {
                let rule = rulePosition(at: ruleTime)
                Rectangle()
                    .fill(Color.ink)
                    .frame(width: Self.ruleWidth, height: frame.height)
                    .position(x: rule, y: frame.midY)
                ForEach(crossings(at: ruleTime), id: \.series) { crossing in
                    Circle()
                        .fill(crossing.series.color)
                        .stroke(Color.surface, lineWidth: 2)
                        .frame(width: dotSize, height: dotSize)
                        .position(x: rule, y: position(of: crossing.height))
                }
            }
            symbols
        }
        .accessibilityHidden(true)
    }

    // VoiceOver can step past the plot's end, and the first moment can start before the plot does, as
    // over the whole history, which starts at the first entry rather than at its hour.
    /// Where the moment's line stands, or nil while none is selected or it starts past the plot's end.
    var ruleTime: Date? {
        guard let moment, moment.start <= plot.domain.upperBound else { return nil }
        return max(moment.start, plot.domain.lowerBound)
    }

    // An hour is a point or two on a week's plot, so a rule at its start would cover the line of an entry
    // that started in it, the one the person most likely picked it for.
    /// Where across the view the moment's line at `time` stands: there, or as little before it as leaves
    /// the line of each entry that started in the moment to be seen beside it.
    func rulePosition(at time: Date) -> CGFloat {
        guard let moment, let first = marked.filter({ $0 >= moment.start && $0 < moment.end }).min() else { return position(of: time) }
        return min(position(of: time), position(of: first) - Self.markClearance)
    }

    // Only the lines brought forward, or the dots of the faded ones would outshine their lines.
    /// Where the moment's line crosses each line at full strength.
    func crossings(at time: Date) -> [Crossing] {
        let crossings = plot.crossings(at: time)
        return plot.drawn.compactMap { series in
            guard forward.leavesAtFullStrength(series), let height = crossings[series] else { return nil }
            return Crossing(series: series, height: height)
        }
    }

    private var symbols: some View {
        let series = plot.drawn
        let ends = plot.ends
        // Smaller beside a plot too low for all of them, as Home's is, rather than over each other.
        let size = Swift.min(symbolSize, frame.height / (CGFloat(max(series.count, 1)) * Self.symbolPitch))
        let half = size / 2
        let positions = series.map { position(of: ends[$0] ?? 0) }
            .apart(by: size * Self.symbolPitch, within: frame.minY + half ... frame.maxY - half)
        return ForEach(Array(zip(series, positions)), id: \.0) { series, position in
            Image(systemName: series.symbolName)
                .resizable()
                .scaledToFit()
                .fontWeight(.semibold)
                .accessibilityHidden(true)
                .foregroundStyle(series.color)
                .opacity(forward.leavesAtFullStrength(series) ? 1 : 0.3)
                .frame(width: size * 1.3, height: size)
                .position(x: frame.maxX + column / 2 + 2, y: position)
        }
    }

    /// The low and the high, at the ends of `span`, each on a thin line across the plot, the high's words over its line and the
    /// low's under it, so neither stands on the series.
    @ViewBuilder private func figures(_ extremes: Extremes, across span: ClosedRange<Double>, color: Color) -> some View {
        figure(extremes.high, at: position(of: span.upperBound), color: color, isOver: true)
        if let low = extremes.low {
            figure(low, at: position(of: span.lowerBound), color: color, isOver: false)
        }
    }

    private func figure(_ words: String, at height: CGFloat, color: Color, isOver: Bool) -> some View {
        Rectangle()
            .fill(color)
            .frame(width: frame.width, height: hairline)
            .overlay(alignment: isOver ? .bottomLeading : .topLeading) {
                Text(words)
                    .font(.footnoteRegular.monospacedDigit())
                    .foregroundStyle(Color.ink)
                    .fixedSize()
                    .padding(.horizontal, .withinItem)
                    // Its own ground, so a pain mark behind it doesn't run through the figure.
                    .background(Color.surface.opacity(0.85))
                    .padding(isOver ? .bottom : .top, hairline)
            }
            .position(x: frame.midX, y: height)
    }

    /// Where `date` stands across the plot.
    private func position(of date: Date) -> CGFloat {
        let length = plot.domain.upperBound.timeIntervalSince(plot.domain.lowerBound)
        guard length > 0 else { return frame.minX }
        return frame.minX + frame.width * date.timeIntervalSince(plot.domain.lowerBound) / length
    }

    /// How far down `height` on the plot stands.
    private func position(of height: Double) -> CGFloat {
        let heights = OverlaidPlot.heights
        return frame.maxY - frame.height * (height - heights.lowerBound) / (heights.upperBound - heights.lowerBound)
    }
}

extension OverlaidChartOverlay {
    /// The lowest and the highest value of a series in words: "Low 29.56 inHg", "High 30.13 inHg".
    struct Extremes: Equatable {
        /// Nil for a series that stands on zero, as sleep does.
        let low: String?
        let high: String
    }

    /// One line's height where the moment's line crosses it.
    struct Crossing {
        let series: OverlaidSeries
        let height: Double
    }
}
