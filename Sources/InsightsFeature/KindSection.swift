import DesignSystem
import InsightsModule
import MigraineLog
import SwiftUI

/// What came before one kind's episodes: its name when more than one kind shows, how many more to
/// log or how many things were checked and the patterns that stood out, then what the person noted
/// before them.
struct KindSection: View {
    /// The kind and its insights.
    let kind: KindInsights
    /// Whether the kind's name heads the section, as it does when another kind shows beside it.
    let showsName: Bool
    /// The units thresholds are written in.
    let units: InsightUnits
    @ScaledMetric(relativeTo: .title2) private var spacing: CGFloat = 16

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
                ForEach(patterns, id: \.exposure) { pattern in
                    PatternCard(
                        sentence: InsightsCopy.sentence(for: pattern, kind: painKind, episodes: kind.insights.episodes, units: units),
                        certainty: InsightsCopy.certainty(pattern.certainty)
                    )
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

    private func sentence(_ words: String) -> some View {
        Text(words)
            .font(.title2Regular)
            .foregroundStyle(Color.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
