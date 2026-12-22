import DesignSystem
import Hunches
import InsightsModule
import SwiftUI

/// One of the person's hunches in a few short lines, numbers first: its conditions, before how many
/// episodes and ordinary days it held, when it last held, when the forecast says it holds next, and
/// how sure that is; then Edit and Delete, Delete asking once to be sure.
///
/// VoiceOver reads each line on its own, its symbols spelled out, and each button apart.
struct HunchCard: View {
    /// The hunch and how it holds up.
    let insight: HunchInsight
    /// Whether the forecast was read.
    let forecastRead: Bool
    /// The units and the calendar the card is written in.
    let units: InsightUnits
    /// Where deleting it stands.
    let removal: HunchRemoval
    /// Opens the builder on it.
    let edit: () -> Void
    /// Asks whether to delete it, deletes it, or keeps it: the step it is given.
    let remove: (HunchRemoval) -> Void
    @ScaledMetric(relativeTo: .title2) private var spacing: CGFloat = 8
    // Fixed rather than scaled: at the accessibility sizes the words need the width more than the
    // card needs room around them.
    private let padding: CGFloat = 12
    @ScaledMetric(relativeTo: .title2) private var cornerRadius: CGFloat = 16
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let id = insight.hunch.id
        let check = insight.check
        let conditions = InsightsCopy.conditions(of: insight.hunch, units: units)
        VStack(alignment: .leading, spacing: spacing) {
            Text(conditions.text)
                .font(.title2Bold)
                .foregroundStyle(Color.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(conditions.spoken)
                .accessibilityAddTraits(.isHeader)
            line(InsightsCopy.held(check.heldBeforeEpisodes, of: check.episodes, ordinaryDays: check.ordinaryDays, kinds: insight.hunch.kinds))
            line(InsightsCopy.lastHeld(check.lastHeld, units: units))
            line(InsightsCopy.forecast(check.nextHolds, forecastRead: forecastRead, units: units))
            Text(InsightsCopy.hunchCertainty(check.certainty))
                .font(.title2Bold)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            switch removal {
            case .confirming(id):
                line(InsightsCopy.deleteHunchQuestion)
                buttons {
                    LargeButton(title: InsightsCopy.deleteHunchConfirm, style: .destructive) { remove(.removing(id)) }
                        .accessibilityIdentifier("confirmDeleteHunch")
                    LargeButton(title: InsightsCopy.keepHunch) { remove(.idle) }
                        .accessibilityIdentifier("keepHunch")
                }
            case .removing(id):
                buttons {
                    LargeButton(title: InsightsCopy.deleteHunchConfirm, style: .destructive) { }
                    LargeButton(title: InsightsCopy.keepHunch) { }
                }
                .disabled(true)
            default:
                if removal == .notRemoved(id) {
                    Text(InsightsCopy.hunchNotRemoved)
                        .font(.title2Regular)
                        .foregroundStyle(Color.actionDestructive)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("hunchNotRemoved")
                }
                buttons {
                    LargeButton(title: InsightsCopy.editHunch, hint: "Opens this hunch to change it.", action: edit)
                        .accessibilityIdentifier("editHunch")
                    LargeButton(title: InsightsCopy.deleteHunch, style: .destructive, hint: "Asks before deleting this hunch.") {
                        remove(.confirming(id))
                    }
                    .accessibilityIdentifier("deleteHunch")
                }
            }
        }
        .padding(padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius).strokeBorder(Color.textSecondary, lineWidth: 1)
        }
        .accessibilityElement(children: .contain)
    }

    /// Two buttons side by side, or one over the other at the accessibility text sizes.
    private func buttons(@ViewBuilder _ content: () -> some View) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: spacing))
            : AnyLayout(HStackLayout(alignment: .top, spacing: spacing))
        return layout(content)
    }

    private func line(_ words: String) -> some View {
        Text(words)
            .font(.title2Regular)
            .foregroundStyle(Color.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
