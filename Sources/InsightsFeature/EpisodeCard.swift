import DesignSystem
import InsightsModule
import SwiftUI

// Two lines of figures until tapped: the date, the pressure and the change around it are what a
// person compares from card to card, and the day after and how rare the change was are what they
// read once one stands out. The whole top of the card is the button, as large a target as the card,
// and VoiceOver reads it as one element naming the day and its figures, then each line under it once
// open. Rejected: a DisclosureGroup, whose label would sit beside the system's chevron and narrow the
// figures' lines.
/// The weather around one of the latest episodes, in a card of short lines: the day and time it was
/// logged, the pressure then and which way it went, and each part of the weather's largest change up
/// to 8 hours after the logged time; tapped open, where the pressure bottomed out in the day after
/// and, when one of those changes was rare at that hour on the person's ordinary days, how rare.
///
/// VoiceOver reads the closed card as one button naming its lines, their signs and abbreviations
/// spelled out ("minus", "hours"), and each line under it on its own once open.
struct EpisodeCard: View {
    /// The weather around the episode.
    let weather: EpisodeWeather
    /// The units and the calendar the card is written in.
    let units: InsightUnits
    /// Whether the day after and the rarity show.
    @Binding var isOpen: Bool
    @ScaledSpacing(.withinItem) private var spacing
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let heading = InsightsCopy.episodeHeading(weather.start, units: units)
        let pressure = InsightsCopy.pressureLine(weather, units: units)
        let around = InsightsCopy.aroundLine(weather, units: units)
        Card {
            VStack(alignment: .leading, spacing: spacing) {
                Button {
                    withAnimation(reduceMotion ? nil : .smooth) {
                        isOpen.toggle()
                    }
                } label: {
                    layout {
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
                        Image(systemName: "chevron.down")
                            .font(.bodyRegular.weight(.semibold))
                            .foregroundStyle(Color.inkMuted)
                            .rotationEffect(.degrees(isOpen ? 180 : 0))
                            .accessibilityHidden(true)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(([heading, pressure.spoken] + (around.map { [$0.spoken] } ?? [])).joined(separator: ". "))
                .accessibilityValue(InsightsCopy.openness(isOpen))
                .accessibilityHint(isOpen ? InsightsCopy.episodeCloseHint : InsightsCopy.episodeOpenHint)
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("episodeCard")
                if isOpen {
                    line(InsightsCopy.nextDayLine(weather, units: units))
                    if let rarity = InsightsCopy.rarityLine(weather, units: units) {
                        Text(rarity)
                            .font(.bodyRegular)
                            .foregroundStyle(Color.inkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    // At the accessibility text sizes the chevron goes under the lines, so they keep the card's width
    // rather than breaking inside a word.
    private var layout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: spacing))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: spacing))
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
