import AllWeatherChart
import BarometerService
import DesignSystem
import PressureHistogramModule
import PressureUnits
import SwiftUI

/// One of the history screen's two histograms: its title, what its bars count, and a bar for each
/// of at most six ranges of pressure, highest first, each named by its range in the person's unit
/// ("29.85–30.00 inHg") and ending in the share of the time the pressure stood in it ("32%");
/// nothing when the period holds no reading of the source, which the source's line chart, above
/// both histograms, says.
///
/// The longest bar is the range the pressure stood in most often, and the others are drawn to its
/// scale. At the accessibility text sizes each range's name stands over its bar rather than beside
/// it, so the bar keeps the width.
///
/// VoiceOver reads the bars as one element: its name and period, then the range of pressures and
/// the narrow range the pressure stood at most often.
struct PressureHistogramPanel: View {
    /// The histogram to draw.
    let histogram: PressureHistogram
    /// The period the histogram covers, which VoiceOver names.
    let period: HistoryPeriod
    // Given by the history screen rather than read from the environment here: ViewInspector builds a
    // child view outside SwiftUI, where an @Environment property holds the host's value only when the
    // library's byte-pattern injection finds exactly one match in the struct's bytes; when it
    // doesn't, the property reads the simulator's.
    /// The locale the ranges, the shares and VoiceOver write a pressure in.
    let locale: Locale
    /// Whether the barometer readings were taken on this device, rather than synced from the
    /// person's iPhone to one with no barometer, which the title then names.
    let barometerIsOnThisDevice: Bool
    /// What the words call this device, "iPhone" or "iPad", whose barometer they name.
    let deviceName: String
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledSpacing(.withinItem) private var lineSpacing
    @ScaledSpacing(.betweenItems) private var barSpacing
    @ScaledSpacing(.withinItem) private var nameSpacing

    // Six at most: wide enough apart that each bar reads as a place the pressure sat, rather than
    // the narrow buckets' comb of slivers, and few enough to take in at a glance.
    /// The most bars the histogram draws.
    private static let barLimit = 6

    var body: some View {
        // Nothing rather than the line chart's sentence again: it stands a few lines up, and a title
        // over a repeat of it reads, and VoiceOver says, the same thing twice.
        if !histogram.buckets.isEmpty {
            VStack(alignment: .leading, spacing: lineSpacing) {
                Text(histogram.source.chartTitle(barometerIsOnThisDevice: barometerIsOnThisDevice, deviceName: deviceName))
                    .font(.bodyRegular.weight(.semibold))
                    .foregroundStyle(Color.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                InlineNote("Share of the \(histogram.source.countName.lowercased()) in each range of pressure")
                    .accessibilityHidden(true)
                bars
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // Plain views rather than a chart: each range's name in text that wraps and grows, which a
    // chart's axis would truncate at the largest sizes, and the share written at the bar's end.
    private var bars: some View {
        let ranges = histogram.ranges(atMost: Self.barLimit)
        let total = max(ranges.map(\.count).reduce(0, +), 1)
        let largest = max(ranges.map(\.count).max() ?? 1, 1)
        // Highest first, as a pressure axis rises.
        let shown = ranges.reversed().map { range in
            Bar(name: name(of: range), share: share(of: range.count, in: total), length: Double(range.count) / Double(largest))
        }
        return Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: barSpacing) {
                    ForEach(shown, id: \.name) { bar in
                        VStack(alignment: .leading, spacing: nameSpacing) {
                            rangeName(bar)
                            ShareBar(share: bar.share, length: bar.length)
                        }
                    }
                }
            } else {
                Grid(alignment: .leading, horizontalSpacing: barSpacing, verticalSpacing: barSpacing) {
                    ForEach(shown, id: \.name) { bar in
                        GridRow(alignment: .center) {
                            rangeName(bar)
                            ShareBar(share: bar.share, length: bar.length)
                        }
                    }
                }
            }
        }
        .padding(.top, .withinItem)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(spokenName), \(period.span)")
        .accessibilityValue(summary)
        .accessibilityIdentifier(histogram.source.chartIdentifier)
    }

    private func rangeName(_ bar: Bar) -> some View {
        Text(bar.name)
            .font(.bodyRegular.monospacedDigit())
            .foregroundStyle(Color.ink)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// A range as its bar names it: "29.85–30.00 inHg", "1010–1015 hPa".
    private func name(of range: PressureRange) -> String {
        let lower = range.lowerBound.formatted(style).digits
        let upper = range.upperBound.formatted(style).digits
        return "\(lower)–\(upper) \(histogram.unit.dimension.symbol)"
    }

    // A range the pressure stood in for a moment says so, rather than "0%" beside a bar of nothing.
    /// `count` of `total` as a whole percentage, "32%", or "<1%" for one above none that rounds to
    /// none.
    private func share(of count: Int, in total: Int) -> String {
        let percent = FloatingPointFormatStyle<Double>.Percent(locale: locale).precision(.fractionLength(0))
        let share = Double(count) / Double(total)
        guard count == 0 || share >= 0.005 else { return "<\(0.01.formatted(percent))" }
        return share.formatted(percent)
    }

    /// The chart's name as VoiceOver says it.
    private var spokenName: String {
        histogram.source.spokenName(barometerIsOnThisDevice: barometerIsOnThisDevice, deviceName: deviceName)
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

    /// What each bar counts: "Hours" or "Minutes".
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

extension PressureHistogramPanel {
    /// One bar as drawn: its range's name, its share in words, and its length against the longest.
    fileprivate struct Bar {
        let name: String
        let share: String
        /// From 0 to 1, the longest bar's 1.
        let length: Double
    }
}

/// A bar in `Color.front` as long as `length` of the room, with `share` written at its end.
private struct ShareBar: View {
    let share: String
    let length: Double
    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 28
    // Room for "100%" at the end of the longest bar, growing with the text.
    @ScaledMetric(relativeTo: .body) private var shareWidth: CGFloat = 52
    @ScaledSpacing(.withinItem) private var gap

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: gap) {
                Rectangle()
                    .fill(Color.front)
                    .frame(width: max(0, geometry.size.width - shareWidth - gap) * length)
                Text(share)
                    .font(.bodyRegular.monospacedDigit())
                    .foregroundStyle(Color.ink)
                    .fixedSize()
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: height)
        .frame(maxWidth: .infinity)
    }
}
