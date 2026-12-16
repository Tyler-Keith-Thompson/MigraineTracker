import BarometerService
import Charts
import DesignSystem
import PressureHistogramModule
import PressureUnits
import SwiftUI

/// One of the history screen's two pressure charts: its title, what its bars count, and the
/// histogram, or a sentence saying there is nothing to chart.
///
/// VoiceOver reads the chart as one element: its name and period, then the range of pressures and
/// the one the pressure stood at most often.
struct PressureHistogramPanel: View {
    /// The histogram to draw.
    let histogram: PressureHistogram
    /// The period the histogram covers, which VoiceOver names.
    let period: HistoryPeriod
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var lineSpacing: CGFloat = 8
    // Tall enough to read the bars at every size, and growing with the axis labels' text.
    @ScaledMetric(relativeTo: .body) private var chartHeight: CGFloat = 220

    var body: some View {
        VStack(alignment: .leading, spacing: lineSpacing) {
            Text(histogram.source.chartTitle)
                .font(.titleBold)
                .foregroundStyle(Color.textPrimary)
                .accessibilityAddTraits(.isHeader)
            if histogram.buckets.isEmpty {
                Text(histogram.source.nothingToChart)
                    .font(.title2Regular)
                    .foregroundStyle(Color.textPrimary)
            } else {
                Text("\(histogram.source.countName) at each pressure, in \(histogram.unit.dimension.symbol)")
                    .font(.bodyRegular)
                    .foregroundStyle(Color.textSecondary)
                    .accessibilityHidden(true)
                chart
                if dynamicTypeSize.isAccessibilitySize {
                    ends
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var chart: some View {
        Chart(histogram.buckets, id: \.lowerBound) { bucket in
            // A rectangle rather than a BarMark: a histogram's bar spans a range of pressures across
            // and runs from zero up, which BarMark takes only one of at a time.
            RectangleMark(
                xStart: .value("Pressure", bucket.lowerBound.value),
                xEnd: .value("Pressure", bucket.upperBound.value),
                yStart: .value(histogram.source.countName, 0),
                yEnd: .value(histogram.source.countName, bucket.count)
            )
            .foregroundStyle(Color.chartBar)
        }
        .chartXScale(domain: domain)
        // Aligned, so the first and last labels sit inside the chart rather than cut off at its
        // edges. At the accessibility sizes even two pressures don't fit under the bars, so the
        // chart's ends are written under it instead (`ends`).
        .chartXAxis {
            AxisMarks(preset: .aligned, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine()
                AxisTick()
                if !dynamicTypeSize.isAccessibilitySize, let pressure = value.as(Double.self) {
                    AxisValueLabel {
                        Text(Measurement(value: pressure, unit: histogram.unit.dimension).formatted(style).digits)
                            .font(.bodyRegular)
                            .foregroundStyle(Color.textSecondary)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: axisLabelCount)) { _ in
                AxisGridLine()
                AxisTick()
                AxisValueLabel()
                    .font(.bodyRegular)
                    .foregroundStyle(Color.textSecondary)
            }
        }
        .frame(height: chartHeight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(histogram.source.spokenName), \(period.span)")
        .accessibilityValue(summary)
        .accessibilityIdentifier(histogram.source.chartIdentifier)
    }

    // At the accessibility sizes the counts' numbers grow taller than a quarter of the chart, so it
    // labels fewer of them rather than letting them run into each other.
    /// How many counts the side of the chart labels.
    private var axisLabelCount: Int {
        dynamicTypeSize.isAccessibilitySize ? 2 : 4
    }

    /// The pressures at the chart's two ends, under its left and right edges, for the accessibility
    /// sizes, where the chart has no room to label its pressures.
    private var ends: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(Measurement(value: domain.lowerBound, unit: histogram.unit.dimension).formatted(style).digits)
            Spacer(minLength: lineSpacing)
            Text(Measurement(value: domain.upperBound, unit: histogram.unit.dimension).formatted(style).digits)
        }
        .font(.bodyRegular)
        .foregroundStyle(Color.textSecondary)
        .accessibilityHidden(true)
    }

    /// The pressures the chart spans, from the lowest bucket's lower bound to the highest's upper
    /// bound.
    private var domain: ClosedRange<Double> {
        // The panel draws a chart only when there are buckets, so both ends exist; zero to one would
        // only ever draw an empty chart.
        let lowest = histogram.buckets.first?.lowerBound.value ?? 0
        let highest = histogram.buckets.last?.upperBound.value ?? 1
        return lowest ... highest
    }

    /// How the axes and VoiceOver write a pressure: the histogram's unit, the screen's locale.
    private var style: PressureFormatStyle {
        .pressure(in: histogram.unit).locale(locale)
    }

    /// What VoiceOver says the chart shows: "From 29.80 to 30.12 inches of mercury. Most often
    /// 29.95 to 29.98 inches of mercury, 41 hours.", or "All at 29.92 inches of mercury, 3 hours."
    /// when every reading rounds to one pressure.
    private var summary: String {
        guard let range = histogram.pressureRange, let mostCommon = histogram.mostCommon else {
            return histogram.source.nothingToChart
        }
        guard range.lowerBound != range.upperBound else {
            return "All at \(range.lowerBound.formatted(style).spoken), \(histogram.source.count(mostCommon.count))."
        }
        let from = range.lowerBound.formatted(style).digits
        let upTo = range.upperBound.formatted(style).spoken
        let bucketFrom = mostCommon.lowerBound.formatted(style).digits
        let bucketUpTo = mostCommon.upperBound.formatted(style).spoken
        let count = histogram.source.count(mostCommon.count)
        return "From \(from) to \(upTo). Most often \(bucketFrom) to \(bucketUpTo), \(count)."
    }
}

extension PressureSource {
    /// The chart's title: "Weather, sea level" or "Your phone's barometer".
    fileprivate var chartTitle: String {
        switch self {
        case .weather: "Weather, sea level"
        case .barometer: "Your phone's barometer"
        }
    }

    /// The chart's name as VoiceOver says it: "Weather sea-level pressure" or "Phone barometer
    /// pressure".
    fileprivate var spokenName: String {
        switch self {
        case .weather: "Weather sea-level pressure"
        case .barometer: "Phone barometer pressure"
        }
    }

    /// What each bar counts, as the axis names it: "Hours" or "Minutes".
    fileprivate var countName: String {
        switch self {
        case .weather: "Hours"
        case .barometer: "Minutes"
        }
    }

    /// `count` of the units each bar counts, in words: "1 hour", "41 minutes".
    fileprivate func count(_ count: Int) -> String {
        switch (self, count) {
        case (.weather, 1): "1 hour"
        case (.weather, _): "\(count) hours"
        case (.barometer, 1): "1 minute"
        case (.barometer, _): "\(count) minutes"
        }
    }

    /// What the panel says in place of a chart when the period holds no reading of the source.
    fileprivate var nothingToChart: String {
        switch self {
        case .weather: "No weather data for this period yet."
        case .barometer: "No barometer readings in this period. The app reads the barometer while it's open."
        }
    }

    /// The chart's accessibility identifier, which tests find it by.
    fileprivate var chartIdentifier: String {
        switch self {
        case .weather: "weatherHistogram"
        case .barometer: "barometerHistogram"
        }
    }
}
