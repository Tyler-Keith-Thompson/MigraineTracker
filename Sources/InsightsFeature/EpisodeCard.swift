import DesignSystem
import InsightsModule
import SwiftUI

// Two lines of figures until tapped: the date, the pressure and the change around it are what a
// person compares from card to card, and the day after and how rare the change was are what they
// read once one stands out. The whole top of the card is the button, as large a target as the card,
// and VoiceOver reads it as one element naming the day and its figures, then each line under it once
// open. At the accessibility text sizes the Disclosure puts the chevron under the lines, so
// they keep the card's width rather than breaking inside a word.
/// The weather around one of the latest episodes, in a card of short lines: the day and time it was
/// logged, the pressure then and which way it went, and each part of the weather's largest change up
/// to 8 hours after the logged time; tapped open, where the pressure bottomed out in the day after
/// and, when one of those changes was rare at that hour on the person's ordinary days, how rare;
/// and, for an episode whose entry noted stress or poor sleep, the Health figures before it beside the
/// person's usual.
///
/// VoiceOver reads the closed card as one button naming its lines, their signs and abbreviations
/// spelled out ("minus", "hours"), and each line under it on its own once open.
struct EpisodeCard: View {
    /// The weather around the episode.
    let weather: EpisodeWeather
    /// The units and the calendar the card is written in.
    let units: InsightUnits
    /// Whether the day after, the rarity and the Health figures show.
    @Binding var isOpen: Bool
    /// The Health figures before the episode, or `nil` when the person noted neither stress nor poor
    /// sleep or Health holds none of them.
    var health: EpisodeHealth?
    @ScaledSpacing(.withinItem) private var spacing

    var body: some View {
        let heading = InsightsCopy.episodeHeading(weather.start, units: units)
        let pressure = InsightsCopy.pressureLine(weather, units: units)
        let around = InsightsCopy.aroundLine(weather, units: units)
        Card {
            Disclosure(
                isExpanded: $isOpen,
                hint: hint,
                identifier: "episodeCard",
                stacksAtAccessibilitySizes: true
            ) {
                VStack(alignment: .leading, spacing: spacing) {
                    line(InsightsCopy.nextDayLine(weather, units: units))
                    if let rarity = InsightsCopy.rarityLine(weather, units: units) {
                        Text(rarity)
                            .font(.bodyRegular)
                            .foregroundStyle(Color.inkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let health {
                        healthFigures(health)
                    }
                }
                .padding(.top, .withinItem)
            } label: {
                VStack(alignment: .leading, spacing: spacing) {
                    Text(heading)
                        .font(.bodyRegular.weight(.semibold))
                        .foregroundStyle(Color.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    line(pressure)
                    if let around {
                        line(around)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(([heading, pressure.spoken] + (around.map { [$0.spoken] } ?? [])).joined(separator: ". "))
            }
        }
        .accessibilityElement(children: .contain)
    }

    /// What VoiceOver says tapping the card does.
    private var hint: String {
        switch (isOpen, health != nil) {
        case (false, false): InsightsCopy.episodeOpenHint
        case (true, false): InsightsCopy.episodeCloseHint
        case (false, true): InsightsCopy.episodeWithHealthOpenHint
        case (true, true): InsightsCopy.episodeWithHealthCloseHint
        }
    }

    // The gap between items above, so the Health figures read as a part of the card of their own,
    // apart from the weather.
    /// What the person noted, then each Health figure on its own line.
    private func healthFigures(_ health: EpisodeHealth) -> some View {
        VStack(alignment: .leading, spacing: spacing) {
            Text(InsightsCopy.episodeHealthHeading(health))
                .font(.bodyRegular)
                .foregroundStyle(Color.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(InsightsCopy.healthLines(health, units: units), id: \.self) { figure in
                line(figure)
            }
        }
        .padding(.top, .betweenItems)
        .accessibilityIdentifier("episodeHealth")
    }

    // Monospaced digits, so the figures of one card line up with the next card's in a column.
    private func line(_ words: CardLine) -> some View {
        Text(words.text)
            .font(.bodyRegular.monospacedDigit())
            .foregroundStyle(Color.ink)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(words.spoken)
    }
}
