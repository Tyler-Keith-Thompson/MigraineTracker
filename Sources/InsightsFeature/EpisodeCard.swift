import DesignSystem
import InsightsModule
import SwiftUI

/// The weather around one of the latest episodes, in large text and a few short lines: the day and
/// time it was logged; the pressure then and which way it went; each part of the weather's largest
/// change up to 8 hours after the logged time; where the pressure bottomed out in the day after; and,
/// when one of those changes was rare at that hour on the person's ordinary days, how rare.
///
/// The heading is a VoiceOver heading and each line reads on its own, its signs and abbreviations
/// spelled out ("minus", "hours").
struct EpisodeCard: View {
    /// The weather around the episode.
    let weather: EpisodeWeather
    /// The units and the calendar the card is written in.
    let units: InsightUnits
    @ScaledMetric(relativeTo: .title2) private var spacing: CGFloat = 8
    @ScaledMetric(relativeTo: .title2) private var padding: CGFloat = 16
    @ScaledMetric(relativeTo: .title2) private var cornerRadius: CGFloat = 16

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            Text(InsightsCopy.episodeHeading(weather.start, units: units))
                .font(.title2Bold)
                .foregroundStyle(Color.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            line(InsightsCopy.pressureLine(weather, units: units))
            if let around = InsightsCopy.aroundLine(weather, units: units) {
                line(around)
            }
            line(InsightsCopy.nextDayLine(weather, units: units))
            if let rarity = InsightsCopy.rarityLine(weather, units: units) {
                Text(rarity)
                    .font(.title2Regular)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius).strokeBorder(Color.textSecondary, lineWidth: 1)
        }
        .accessibilityElement(children: .contain)
    }

    private func line(_ words: CardLine) -> some View {
        Text(words.text)
            .font(.title2Regular)
            .foregroundStyle(Color.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(words.spoken)
    }
}
