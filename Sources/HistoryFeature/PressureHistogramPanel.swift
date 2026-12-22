import BarometerService
import Charts
import DesignSystem
import PressureHistogramModule
import PressureUnits
import SwiftUI

/// One of the history screen's two histograms: its title, what its bars count, and the bars;
/// nothing when the period holds no reading of the source, which the source's line chart, above
/// both histograms, says.
///
/// VoiceOver reads the chart as one element: its name and period, then the range of pressures and
/// the one the pressure stood at most often.
struct PressureHistogramPanel: View {
    /// The histogram to draw.
    let histogram: PressureHistogram
    /// The period the histogram covers, which VoiceOver names.
    let period: HistoryPeriod
    // Given by the history screen rather than read from the environment here: ViewInspector builds a
    // child view outside SwiftUI, where an @Environment property holds the host's value only when the
    // library's byte-pattern injection finds exactly one match in the struct's bytes; when it
    // doesn't, the property reads the simulator's.
    /// The locale the axes and VoiceOver write a pressure in.
    let locale: Locale
    /// Whether the barometer readings were taken on this device, rather than synced from the
    /// person's iPhone to one with no barometer, which the title then names.
    let barometerIsOnThisDevice: Bool
    /// What the words call this device, "iPhone" or "iPad", whose barometer they name.
    let deviceName: String
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var lineSpacing: CGFloat = 8
    // Tall enough to read the bars at every size, and growing with the axis labels' text.
    @ScaledMetric(relativeTo: .body) private var chartHeight: CGFloat = 220

    var body: some View {
        // Nothing rather than the line chart's sentence again: it stands a few lines up, and a title
        // over a repeat of it reads, and VoiceOver says, the same thing twice.
        if !histogram.buckets.isEmpty {
            VStack(alignment: .leading, spacing: lineSpacing) {
                Text(histogram.source.chartTitle(barometerIsOnThisDevice: barometerIsOnThisDevice, deviceName: deviceName))
                    .font(.titleBold)
                    .foregroundStyle(Color.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text("\(histogram.source.countName) at each pressure, in \(histogram.unit.dimension.symbol)")
                    .font(.bodyRegular)
                    .foregroundStyle(Color.textSecondary)
                    .accessibilityHidden(true)
                chart
                if dynamicTypeSize.isAccessibilitySize {
                    ends
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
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
        .accessibilityLabel("\(spokenName), \(period.span)")
        .accessibilityValue(summary)
        .accessibilityIdentifier(histogram.source.chartIdentifier)
    }

    /// The chart's name as VoiceOver says it.
    private var spokenName: String {
        histogram.source.spokenName(barometerIsOnThisDevice: barometerIsOnThisDevice, deviceName: deviceName)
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
        // The panel draws no chart without buckets, so this never speaks.
        guard let range = histogram.pressureRange, let mostCommon = histogram.mostCommon else {
            return ""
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

// The history keeps no forecast, so no panel shows the forecast's words yet.
extension PressureSource {
    // An iPhone's barometer keeps "phone", as people say it. Another device with a barometer, an
    // iPad, charts its own readings and the iPhone's synced ones, the iPhone's standing in a minute
    // both read, so the title names both rather than claim the line is the iPad's alone; on an
    // iPhone an iPad's minutes are the exception, read only while the iPhone read none.
    /// The chart's title: "Weather, sea level", "Your phone's barometer" (on an iPad, "Barometer,
    /// from your iPad and iPhone"), or on a device with no barometer of its own, "Barometer, from your iPhone".
    fileprivate func chartTitle(barometerIsOnThisDevice: Bool, deviceName: String) -> String {
        switch self {
        case .weather: "Weather, sea level"
        case .barometer where !barometerIsOnThisDevice: "Barometer, from your iPhone"
        case .barometer where deviceName == "iPhone": "Your phone's barometer"
        case .barometer: "Barometer, from your \(deviceName) and iPhone"
        case .forecast: "Forecast, sea level"
        }
    }

    /// The chart's name as VoiceOver says it: "Weather sea-level pressure", "Phone barometer
    /// pressure" (on an iPad, "Barometer pressure from your iPad and iPhone"), or "Barometer pressure from your iPhone".
    fileprivate func spokenName(barometerIsOnThisDevice: Bool, deviceName: String) -> String {
        switch self {
        case .weather: "Weather sea-level pressure"
        case .barometer where !barometerIsOnThisDevice: "Barometer pressure from your iPhone"
        case .barometer where deviceName == "iPhone": "Phone barometer pressure"
        case .barometer: "Barometer pressure from your \(deviceName) and iPhone"
        case .forecast: "Forecast sea-level pressure"
        }
    }

    /// What each bar counts, as the axis names it: "Hours" or "Minutes".
    fileprivate var countName: String {
        switch self {
        case .weather, .forecast: "Hours"
        case .barometer: "Minutes"
        }
    }

    /// `count` of the units each bar counts, in words: "1 hour", "41 minutes".
    fileprivate func count(_ count: Int) -> String {
        switch (self, count) {
        case (.weather, 1), (.forecast, 1): "1 hour"
        case (.weather, _), (.forecast, _): "\(count) hours"
        case (.barometer, 1): "1 minute"
        case (.barometer, _): "\(count) minutes"
        }
    }

    /// The chart's accessibility identifier, which tests find it by.
    fileprivate var chartIdentifier: String {
        switch self {
        case .weather: "weatherHistogram"
        case .barometer: "barometerHistogram"
        case .forecast: "forecastHistogram"
        }
    }
}
