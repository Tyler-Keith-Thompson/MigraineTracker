import DesignSystem
import InsightsModule
import MigraineLog
import SwiftUI

/// What came before one kind's episodes: its name when more than one kind shows; until enough
/// episodes can be compared, how many are logged, why some wait or can't be compared, and when
/// patterns can start, how many more to log or what Headfront needs; from then, how many things
/// were checked and the patterns that stood out; then, under "Your latest migraines" ("Your latest
/// migraine" over one), an early look at the latest episodes the patterns don't cover yet; and
/// last, what the person noted before them.
///
/// The early look opens on a summary of what its episodes had in common, in the writer's words, or
/// how many things were checked when none has weather around it and no rare event came before them,
/// with "too early to tell"; then one line saying which hours the cards read, and a card for each
/// episode, the weather around it and the day after (``EpisodeCard``); then, under "Also before
/// them", a card for each rare event that came before them, with how many of them it came before and
/// how often it comes before ordinary days.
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
    @ScaledMetric(relativeTo: .title2) private var spacing: CGFloat = 16
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let painKind = kind.category.kind
        VStack(alignment: .leading, spacing: spacing) {
            if showsName {
                Text(painKind.title)
                    .font(.titleBold)
                    .foregroundStyle(Color.textPrimary)
                    .accessibilityAddTraits(.isHeader)
            }
            switch kind.insights.search {
            case .needsMoreEpisodes(let counts):
                sentence(InsightsCopy.waiting(counts, logged: kind.insights.episodes, kind: painKind, units: units))
            case .checked(let count, let patterns):
                sentence(InsightsCopy.checked(count, standingOut: patterns.count, kind: painKind))
                cardLayout {
                    patternCards(patterns, kind: painKind)
                }
            }
            if let look = kind.insights.earlyLook {
                heading(InsightsCopy.latestHeading(painKind, episodes: look.starts.count))
                if let summary = kind.summary {
                    PatternCard(sentence: summary, certainty: InsightsCopy.certainty(look.certainty, episodes: look.starts.count, kind: painKind))
                        .accessibilityIdentifier("weatherSummary")
                }
                if let around = kind.insights.weatherAround, !around.episodes.isEmpty {
                    Text(InsightsCopy.windowNote)
                        .font(.title2Regular)
                        .foregroundStyle(Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("windowNote")
                    cardLayout {
                        ForEach(around.episodes, id: \.start) { weather in
                            EpisodeCard(weather: weather, units: units)
                        }
                    }
                }
                // Every sign, the summary's words or not: an early sign's event spans a day or 3
                // hours at a fixed threshold, the summary's 12 or 6 hours at its episodes' median,
                // so no summary states the event a sign names, at its size and rate.
                if !look.signs.isEmpty {
                    heading(InsightsCopy.alsoBeforeHeading(episodes: look.starts.count))
                    cardLayout {
                        earlySigns(look.signs, in: look, kind: painKind)
                    }
                }
            }
            if !kind.insights.triggers.isEmpty {
                heading(InsightsCopy.notedHeading)
                ForEach(kind.insights.triggers, id: \.trigger) { count in
                    sentence(InsightsCopy.noted(count, of: kind.insights.episodes, kind: painKind))
                }
            }
        }
    }

    /// Whether the cards stand two to a row: in a regular width, below the accessibility text sizes.
    private var showsTwoColumns: Bool {
        horizontalSizeClass == .regular && !dynamicTypeSize.isAccessibilitySize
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
                certainty: InsightsCopy.certainty(pattern.certainty, episodes: pattern.episodesWithData, kind: painKind)
            )
        }
    }

    /// A card for each of `signs` of `look`, of the kind `painKind`.
    private func earlySigns(_ signs: [EarlySign], in look: EarlyLook, kind painKind: PainKind) -> some View {
        ForEach(signs, id: \.exposure) { sign in
            PatternCard(
                sentence: InsightsCopy.earlySign(sign, in: look, kind: painKind, units: units),
                certainty: InsightsCopy.certainty(look.certainty, episodes: look.starts.count, kind: painKind)
            )
        }
    }

    private func heading(_ words: String) -> some View {
        Text(words)
            .font(.title2Bold)
            .foregroundStyle(Color.textPrimary)
            .accessibilityAddTraits(.isHeader)
    }

    private func sentence(_ words: String) -> some View {
        Text(words)
            .font(.title2Regular)
            .foregroundStyle(Color.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
