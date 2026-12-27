import DesignSystem
import MigraineLogging
import SwiftUI

/// The entries whose save failed once no screen showed it, in one card over whichever screen shows:
/// for each, in the order they were lost, that it wasn't saved and when it started, "Try again" and a
/// dismissal; that it is being saved while it is; once it is saved, that it was.
///
/// As tall as its words, up to the height it is offered, past which it scrolls.
struct LostMigrainesCard: View {
    /// The entries lost.
    let entries: [LostMigraine]
    /// How an entry's start is written.
    let dates: LostMigraineDates
    /// Saves the entry again.
    let retry: (LostMigraine) -> Void
    /// Drops the entry, or puts away that it was saved.
    let dismiss: (LostMigraine) -> Void
    @ScaledSpacing(.betweenItems) private var itemSpacing

    var body: some View {
        ViewThatFits(in: .vertical) {
            card
            ScrollView { card }
        }
    }

    private var card: some View {
        Card {
            VStack(alignment: .leading, spacing: itemSpacing) {
                ForEach(entries) { lost in
                    if lost.id != entries.first?.id {
                        Hairline()
                    }
                    LostMigraineRow(lost: lost, dates: dates) {
                        retry(lost)
                    } dismiss: {
                        dismiss(lost)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// One entry in the card.
private struct LostMigraineRow: View {
    let lost: LostMigraine
    let dates: LostMigraineDates
    let retry: () -> Void
    let dismiss: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledSpacing(.betweenItems) private var itemSpacing
    @ScaledSpacing(.withinItem) private var lineSpacing

    // Beside the words, the dismissal leaves them a word's width at the accessibility sizes, so it goes
    // under them there.
    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: itemSpacing) {
                words
                retryButton
                dismissButton
            }
        } else {
            HStack(alignment: .top, spacing: itemSpacing) {
                VStack(alignment: .leading, spacing: itemSpacing) {
                    words
                    retryButton
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                dismissButton
            }
        }
    }

    @ViewBuilder private var retryButton: some View {
        if lost.standing != .saved {
            Button("Try again", action: retry)
                .buttonStyle(.compact)
                .disabled(!lost.standing.canBeSaved)
                .accessibilityLabel("Try again to save your \(lost.entry.kind.name) of \(dates.dayAndTime(lost.entry.start))")
                .accessibilityInputLabels(["Try again"])
                .accessibilityIdentifier("saveLostMigraine")
        }
    }

    private var dismissButton: some View {
        Button(action: dismiss) {
            Image(systemName: "xmark")
        }
        .buttonStyle(.icon)
        .disabled(lost.standing == .saving)
        .accessibilityLabel(lost.standing == .saved ? "Close" : "Leave it unsaved")
        .accessibilityIdentifier("dismissLostMigraine")
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: lineSpacing) {
            if lost.standing == .saved {
                SavedNote(lost.title)
                    .accessibilityIdentifier("lostMigraineSaved")
            } else {
                Text(lost.title)
                    .font(.bodyEmphasized)
                    .foregroundStyle(lost.standing == .saving ? Color.ink : Color.signal)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("lostMigraine")
            }
            Text(lost.detail(dates))
                .font(.bodyRegular)
                .foregroundStyle(Color.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
