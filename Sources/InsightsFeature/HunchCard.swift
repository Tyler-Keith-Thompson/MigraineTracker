import DesignSystem
import Hunches
import InsightsModule
import SwiftUI

/// One of the person's hunches in a card of a few short lines, numbers first: its conditions, before
/// how many episodes and ordinary days it held, when it last held, when the forecast says it holds
/// next, and how sure that is (``CertaintyLabel``); that it was saved, once the builder keeps it, until
/// the next action; then Edit and Delete, Delete asking once to be sure.
///
/// VoiceOver reads each line on its own, its symbols spelled out, and each button apart. In a
/// regular width the card spans the width between the margins and its lines keep to the width a
/// line reads well at.
struct HunchCard: View {
    /// The hunch and how it holds up.
    let insight: HunchInsight
    /// Whether the forecast was read.
    let forecastRead: Bool
    /// The units and the calendar the card is written in.
    let units: InsightUnits
    /// Where deleting it stands.
    let removal: HunchRemoval
    // One state serves every card, so opening another hunch while one is kept would drop what that ends in.
    /// Whether a hunch, this one or another, is being kept, while Edit is off.
    let isSaving: Bool
    /// Whether it was just kept, which the card says.
    let isJustKept: Bool
    /// Whether the insights, this card's lines among them, are from before it was kept.
    let isOutOfDate: Bool
    /// Whether it was removed since these insights were worked out, so nothing is offered for it.
    let isRemoved: Bool
    /// Opens the builder on it.
    let edit: () -> Void
    /// Asks whether to delete it, deletes it, or keeps it: the step it is given.
    let remove: (HunchRemoval) -> Void
    @ScaledSpacing(.withinItem) private var spacing
    @ScaledSpacing(.betweenItems) private var buttonSpacing
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let id = insight.hunch.id
        let check = insight.check
        let conditions = InsightsCopy.conditions(of: insight.hunch, units: units)
        Card {
            VStack(alignment: .leading, spacing: spacing) {
                Text(conditions.text)
                    .font(.bodyRegular.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Color.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(conditions.spoken)
                    .accessibilityAddTraits(.isHeader)
                    .leadingReadableWidth()
                line(InsightsCopy.held(check.heldBeforeEpisodes, of: check.episodes, ordinaryDays: check.ordinaryDays, kinds: insight.hunch.kinds))
                line(InsightsCopy.lastHeld(check.lastHeld, units: units))
                line(InsightsCopy.forecast(check.nextHolds, forecastRead: forecastRead, units: units))
                CertaintyLabel(words: InsightsCopy.hunchCertainty(check.certainty), certainty: check.certainty)
                if isJustKept {
                    HunchKeptNote(isOutOfDate: isOutOfDate)
                        .padding(.top, spacing)
                }
                actions(id)
                    .padding(.top, spacing)
            }
        }
        .accessibilityElement(children: .contain)
    }

    /// Edit and Delete, or the question Delete asks, for the hunch with `id`.
    @ViewBuilder private func actions(_ id: UUID) -> some View {
        switch removal {
        case .confirming(id):
            VStack(alignment: .leading, spacing: buttonSpacing) {
                line(InsightsCopy.deleteHunchQuestion)
                buttons {
                    Button(InsightsCopy.deleteHunchConfirm) { remove(.removing(id)) }
                        .buttonStyle(.destructive)
                        .accessibilityIdentifier("confirmDeleteHunch")
                    Button(InsightsCopy.keepHunch) { remove(.idle) }
                        .buttonStyle(.compact)
                        .accessibilityIdentifier("keepHunch")
                }
            }
        case .removedOutOfDate(id):
            // Nothing more to do with a hunch that is gone.
            HunchFailureWords(InsightsCopy.hunchRemovedOutOfDate)
                .accessibilityIdentifier("hunchRemovedOutOfDate")
        case .removing(id):
            buttons {
                Button(InsightsCopy.deleteHunchConfirm) { }
                    .buttonStyle(.destructive)
                Button(InsightsCopy.keepHunch) { }
                    .buttonStyle(.compact)
            }
            .disabled(true)
        case _ where isRemoved:
            // What shows once the words that it was deleted are put away, until a refresh takes the card.
            InlineNote(InsightsCopy.hunchGone)
                .accessibilityIdentifier("hunchGone")
        default:
            VStack(alignment: .leading, spacing: buttonSpacing) {
                if removal == .notRemoved(id) {
                    HunchFailureWords(InsightsCopy.hunchNotRemoved)
                        .accessibilityIdentifier("hunchNotRemoved")
                }
                buttons {
                    Button(InsightsCopy.editHunch, action: edit)
                        .buttonStyle(.text)
                        .disabled(isSaving)
                        .accessibilityHint("Opens this hunch to change it.")
                        .accessibilityIdentifier("editHunch")
                    Button(InsightsCopy.deleteHunch) { remove(.confirming(id)) }
                        .buttonStyle(.destructive)
                        // As for Edit: asking about another would drop what the delete running ends in.
                        .disabled(removal.isRemoving)
                        .accessibilityHint("Asks before deleting this hunch.")
                        .accessibilityIdentifier("deleteHunch")
                }
            }
        }
    }

    /// Two buttons side by side, or one over the other at the accessibility text sizes.
    private func buttons(@ViewBuilder _ content: () -> some View) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: buttonSpacing))
            : AnyLayout(HStackLayout(alignment: .center, spacing: buttonSpacing))
        return layout(content)
    }

    // Monospaced digits, so a count or a time doesn't shift as it changes. Held to the readable
    // width, as the card's lines are sentences, while the card spans the width between the margins.
    private func line(_ words: String) -> some View {
        Text(words)
            .font(.bodyRegular.monospacedDigit())
            .foregroundStyle(Color.ink)
            .fixedSize(horizontal: false, vertical: true)
            .leadingReadableWidth()
    }
}
