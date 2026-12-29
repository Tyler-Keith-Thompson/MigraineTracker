import DesignSystem
import MigraineLogging
import SwiftUI

/// The entries whose save, removal or edit failed once no screen showed it, in one card over whichever
/// screen shows: for each change, in the order they were lost, that it wasn't made and when the entry
/// started, "Try again" and a dismissal; that it is being tried again while it is; once it is done, that it was.
///
/// As tall as its words, up to the height it is offered, past which it scrolls.
struct LostMigrainesCard: View {
    /// The changes lost, each with its entry.
    let entries: [LostMigraine]
    /// How an entry's start is written.
    let dates: LostMigraineDates
    /// Tries the change again.
    let retry: (LostMigraine) -> Void
    /// Drops the change, or puts away that it was made.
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
                    LostMigraineRow(lost: lost, canTryAgain: entries.canTryAgain(lost), dates: dates) {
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

/// One lost change in the card.
private struct LostMigraineRow: View {
    let lost: LostMigraine
    /// Whether a try can start: not while one of any change to the entry runs.
    let canTryAgain: Bool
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
        if lost.standing != .done {
            Button("Try again", action: retry)
                .buttonStyle(.compact)
                .disabled(!canTryAgain)
                .accessibilityLabel(lost.tryAgainLabel(dates))
                .accessibilityInputLabels(["Try again"])
                .accessibilityIdentifier("retryLostMigraine")
        }
    }

    private var dismissButton: some View {
        Button(action: dismiss) {
            Image(systemName: "xmark")
        }
        .buttonStyle(.icon)
        .disabled(lost.standing == .tryingAgain)
        .accessibilityLabel(lost.dismissalLabel)
        .accessibilityIdentifier("dismissLostMigraine")
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: lineSpacing) {
            if lost.standing == .done {
                SavedNote(lost.title)
                    .accessibilityIdentifier("lostMigraineDone")
            } else {
                Text(lost.title)
                    .font(.bodyEmphasized)
                    .foregroundStyle(lost.standing == .tryingAgain ? Color.ink : Color.signal)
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
