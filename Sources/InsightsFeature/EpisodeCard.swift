import DesignSystem
import InsightsModule
import MigraineLog
import SwiftUI

/// The weather around one of the latest episodes, in large text and a few lines: when it was logged
/// and why the hours after it count too, and the pressure then; under "Before", a line for each part
/// of the weather that changed unusually for the hour in the day before, over its most unusual span
/// (``EpisodeWeather/beforeSide``), and the rest in one sentence; under "After", the same for the 8
/// hours after (``EpisodeWeather/afterSide``), and where the pressure went in the day after.
///
/// Each heading is a VoiceOver heading and each line reads on its own, so a person can move through
/// a long card a part at a time.
struct EpisodeCard: View {
    /// The weather around the episode.
    let weather: EpisodeWeather
    /// The kind of pain.
    let kind: PainKind
    /// The units and the calendar the card is written in.
    let units: InsightUnits
    @ScaledMetric(relativeTo: .title2) private var spacing: CGFloat = 8
    @ScaledMetric(relativeTo: .title2) private var sectionSpacing: CGFloat = 16
    @ScaledMetric(relativeTo: .title2) private var padding: CGFloat = 16
    @ScaledMetric(relativeTo: .title2) private var cornerRadius: CGFloat = 16

    var body: some View {
        VStack(alignment: .leading, spacing: sectionSpacing) {
            VStack(alignment: .leading, spacing: spacing) {
                heading(InsightsCopy.episodeHeading(weather.start, kind: kind, units: units), color: .textPrimary)
                line(InsightsCopy.logged(weather.start, kind: kind, units: units))
                line(InsightsCopy.pressureThen(weather.pressure, units: units))
            }
            let before = weather.beforeSide
            if !before.unusual.isEmpty || !before.ordinary.isEmpty || !before.steady.isEmpty {
                VStack(alignment: .leading, spacing: spacing) {
                    heading(InsightsCopy.beforeHeading, color: .textSecondary)
                    ForEach(before.unusual, id: \.quantity) { change in
                        line(InsightsCopy.change(change, start: weather.start, units: units))
                    }
                    if let rest = InsightsCopy.unremarkable(ordinary: before.ordinary, steady: before.steady, start: weather.start, units: units) {
                        line(rest)
                    }
                }
            }
            let after = weather.afterSide
            VStack(alignment: .leading, spacing: spacing) {
                heading(InsightsCopy.afterHeading(known: weather.hoursAfterKnown), color: .textSecondary)
                if after.unusual.isEmpty && after.ordinary.isEmpty {
                    line(InsightsCopy.nothingAfter(known: weather.hoursAfterKnown))
                }
                ForEach(after.unusual, id: \.event) { occurrence in
                    line(InsightsCopy.eventAfter(occurrence, start: weather.start, units: units))
                }
                if let rest = InsightsCopy.unremarkable(ordinary: after.ordinary, steady: [], start: weather.start, units: units) {
                    line(rest)
                }
                line(InsightsCopy.lowAhead(weather.low, units: units))
            }
        }
        .padding(padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius).strokeBorder(Color.textSecondary, lineWidth: 1)
        }
        .accessibilityElement(children: .contain)
    }

    private func heading(_ words: String, color: Color) -> some View {
        Text(words)
            .font(.title2Bold)
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }

    private func line(_ words: String) -> some View {
        Text(words)
            .font(.title2Regular)
            .foregroundStyle(Color.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
