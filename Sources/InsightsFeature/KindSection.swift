import DesignSystem
import InsightsModule
import MigraineLog
import SwiftUI

/// What came before one kind's episodes: its name when more than one kind shows, how many more to
/// log or how many things were checked and the patterns that stood out, then what the person noted
/// before them.
///
/// In a regular width, such as a full-screen iPad's, the patterns' cards stand two to a row, up to
/// the accessibility text sizes, where one to a row keeps each sentence's lines long enough to read.
struct KindSection: View {
    /// The kind and its insights.
    let kind: KindInsights
    /// Whether the kind's name heads the section, as it does when another kind shows beside it.
    let showsName: Bool
    /// The units thresholds are written in.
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
            case .needsMoreEpisodes(let count):
                sentence(InsightsCopy.needsMore(count, of: painKind))
            case .checked(let count, let patterns):
                sentence(InsightsCopy.checked(count, standingOut: patterns.count, kind: painKind))
                if showsTwoColumns {
                    LazyVGrid(
                        columns: Array(repeating: GridItem(.flexible(), spacing: spacing, alignment: .top), count: 2),
                        alignment: .leading,
                        spacing: spacing
                    ) {
                        cards(patterns, kind: painKind)
                    }
                } else {
                    cards(patterns, kind: painKind)
                }
            }
            if !kind.insights.triggers.isEmpty {
                Text(InsightsCopy.notedHeading)
                    .font(.title2Bold)
                    .foregroundStyle(Color.textPrimary)
                    .accessibilityAddTraits(.isHeader)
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

    /// A card for each of `patterns`, of the kind `painKind`.
    private func cards(_ patterns: [Pattern], kind painKind: PainKind) -> some View {
        ForEach(patterns, id: \.exposure) { pattern in
            PatternCard(
                sentence: InsightsCopy.sentence(for: pattern, kind: painKind, episodes: kind.insights.episodes, units: units),
                certainty: InsightsCopy.certainty(pattern.certainty)
            )
        }
    }

    private func sentence(_ words: String) -> some View {
        Text(words)
            .font(.title2Regular)
            .foregroundStyle(Color.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
