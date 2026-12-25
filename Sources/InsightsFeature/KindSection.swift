import DesignSystem
import InsightsModule
import MigraineLog
import SwiftUI

// The early look first: what the latest episodes shared is what a person opens the screen for, and
// the patterns, which need months of episodes, follow. The signs and the notes come last, closed with
// their counts, so the screen opens on the summary, its cards and the patterns alone. Without a
// summary the signs are what the early look says, so they show open under its heading instead.
/// What came before one kind's episodes: the kind's name when more than one kind shows; then, under
/// "Your latest migraines" ("Your latest migraine" over one), the summary of what the latest episodes
/// shared and a card for each (``EpisodeCard``); then, under "Patterns", until enough episodes can be
/// compared, three short lines on how many are logged, why some wait and when patterns can start, and
/// from then how many things were checked and a card for each pattern that stood out; and last,
/// closed until opened, "Also before them (N)", a card for each rare event that came before the
/// latest episodes, and "What you noted (N)", what the person noted before them. With no summary,
/// the rare events' cards show open under "Your latest migraines" instead of under "Also before
/// them".
///
/// The summary is in the writer's words, or how many things were checked when none has weather
/// around it and no rare event came before them, with "too early to tell" (``CertaintyLabel``).
///
/// In a regular width, such as a full-screen iPad's, the cards stand two to a row, up to the
/// accessibility text sizes, where one to a row keeps each sentence's lines long enough to read.
struct KindSection: View {
    /// The kind and its insights.
    let kind: KindInsights
    /// Whether the kind's name heads the section, as it does when another kind shows beside it.
    let showsName: Bool
    /// The units thresholds and days are written in.
    let units: InsightUnits
    /// What the person opened on the screen.
    @Binding var opened: Set<InsightsDisclosure>
    // The gaps grow with the text: between this kind's sections, between the closed ones, and within
    // one, as History's are.
    @ScaledSpacing(.betweenSections) private var sectionSpacing
    @ScaledSpacing(.betweenGroups) private var groupSpacing
    @ScaledSpacing(.betweenItems) private var spacing
    @ScaledSpacing(.withinItem) private var lineSpacing
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let painKind = kind.category.kind
        // The kind's name sits a group's gap over the sections it names, which stand a section's apart.
        VStack(alignment: .leading, spacing: groupSpacing) {
            if showsName {
                Text(painKind.title)
                    .font(.sectionHeading)
                    .foregroundStyle(Color.ink)
                    .accessibilityAddTraits(.isHeader)
            }
            sections(painKind)
        }
    }

    /// The kind's sections, a section's gap apart.
    private func sections(_ painKind: PainKind) -> some View {
        VStack(alignment: .leading, spacing: sectionSpacing) {
            if let look = kind.insights.earlyLook {
                group(InsightsCopy.latestHeading(painKind, episodes: look.starts.count)) {
                    if let summary = kind.summary {
                        WeatherSummaryParagraph(
                            summary: summary,
                            certainty: InsightsCopy.certainty(look.certainty, episodes: look.starts.count, kind: painKind),
                            level: look.certainty
                        )
                        .accessibilityIdentifier("weatherSummary")
                    }
                    if let around = kind.insights.weatherAround, !around.episodes.isEmpty {
                        cardLayout {
                            ForEach(around.episodes, id: \.start) { weather in
                                EpisodeCard(
                                    weather: weather,
                                    units: units,
                                    isOpen: $opened.isOpen(.episode(kind.category, weather.start)),
                                    health: kind.insights.episodeHealth[weather.start]
                                )
                            }
                        }
                    }
                    if kind.summary == nil, !look.signs.isEmpty {
                        cardLayout {
                            earlySigns(look.signs, in: look, kind: painKind)
                        }
                        .accessibilityIdentifier("latestSigns")
                    }
                }
            }
            group(InsightsCopy.patternsHeading) {
                switch kind.insights.search {
                case .needsMoreEpisodes(let counts):
                    VStack(alignment: .leading, spacing: lineSpacing) {
                        ForEach(InsightsCopy.waiting(counts, logged: kind.insights.episodes, kind: painKind, units: units), id: \.self) { line in
                            sentence(line)
                        }
                    }
                    .accessibilityIdentifier("waiting")
                case .checked(let count, let patterns):
                    sentence(InsightsCopy.checked(count, standingOut: patterns.count, kind: painKind))
                    cardLayout {
                        patternCards(patterns, kind: painKind)
                    }
                }
            }
            closedSections(painKind)
        }
    }

    // Every sign, the summary's words or not: an early sign's event spans a day or 3 hours at a fixed
    // threshold, the summary's 12 or 6 hours at its episodes' median, so no summary states the event a
    // sign names, at its size and rate.
    /// The early signs, when a summary leads the early look, and the notes, each closed until opened,
    /// with how many it holds.
    @ViewBuilder private func closedSections(_ painKind: PainKind) -> some View {
        let signs = kind.insights.earlyLook.flatMap { look in look.signs.isEmpty || kind.summary == nil ? nil : look }
        let triggers = kind.insights.triggers
        if signs != nil || !triggers.isEmpty {
            VStack(alignment: .leading, spacing: groupSpacing) {
                if let look = signs {
                    SectionDisclosure(
                        title: InsightsCopy.counted(InsightsCopy.alsoBeforeHeading(episodes: look.starts.count), look.signs.count),
                        isOpen: $opened.isOpen(.alsoBefore(kind.category)),
                        identifier: "alsoBefore"
                    ) {
                        cardLayout {
                            earlySigns(look.signs, in: look, kind: painKind)
                        }
                    }
                }
                if !triggers.isEmpty {
                    SectionDisclosure(
                        title: InsightsCopy.counted(InsightsCopy.notedHeading, triggers.count),
                        isOpen: $opened.isOpen(.noted(kind.category)),
                        identifier: "noted"
                    ) {
                        ForEach(triggers, id: \.trigger) { count in
                            sentence(InsightsCopy.noted(count, of: kind.insights.episodes, kind: painKind))
                        }
                    }
                }
            }
        }
    }

    /// Whether the cards stand two to a row: in a regular width, below the accessibility text sizes.
    private var showsTwoColumns: Bool {
        horizontalSizeClass == .regular && !dynamicTypeSize.isAccessibilitySize
    }

    /// `content` under a ``SectionHeading`` reading `title`.
    private func group(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: spacing) {
            SectionHeading(title)
            content()
        }
    }

    /// `cards` two to a row where ``showsTwoColumns``, else one under another.
    @ViewBuilder private func cardLayout(@ViewBuilder _ cards: () -> some View) -> some View {
        if showsTwoColumns {
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: spacing, alignment: .top), count: 2),
                alignment: .leading,
                spacing: spacing
            ) {
                cards()
            }
        } else {
            cards()
        }
    }

    /// A card for each of `patterns`, of the kind `painKind`.
    private func patternCards(_ patterns: [Pattern], kind painKind: PainKind) -> some View {
        ForEach(patterns, id: \.exposure) { pattern in
            PatternCard(
                sentence: InsightsCopy.sentence(for: pattern, kind: painKind, episodes: kind.insights.episodes, units: units),
                certainty: InsightsCopy.certainty(pattern.certainty, episodes: pattern.episodesWithData, kind: painKind),
                level: pattern.certainty
            )
        }
    }

    /// A card for each of `signs` of `look`, of the kind `painKind`.
    private func earlySigns(_ signs: [EarlySign], in look: EarlyLook, kind painKind: PainKind) -> some View {
        ForEach(signs, id: \.exposure) { sign in
            PatternCard(
                sentence: InsightsCopy.earlySign(sign, in: look, kind: painKind, units: units),
                certainty: InsightsCopy.certainty(look.certainty, episodes: look.starts.count, kind: painKind),
                level: look.certainty
            )
        }
    }

    private func sentence(_ words: String) -> some View {
        Text(words)
            .font(.bodyRegular)
            .foregroundStyle(Color.ink)
            .fixedSize(horizontal: false, vertical: true)
            .leadingReadableWidth()
    }
}
