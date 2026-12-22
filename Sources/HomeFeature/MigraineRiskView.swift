import DesignSystem
import MigraineLog
import SwiftUI

/// The risks under the home screen's pressure: the main kind's level in large type with a symbol,
/// what it is for and what decided it under it, all of it one sentence for VoiceOver; under it, in
/// smaller type, a line for each other kind logged; and, while the person hasn't been asked, an offer
/// to notify them when a risk turns high. While the risks are worked out again and it takes a
/// while, "Updating…" under the main kind's.
struct MigraineRiskView: View {
    /// What the view shows and speaks of the main kind's risk.
    let label: MigraineRiskLabel
    /// A line for each other kind logged, in the order they show.
    let others: [KindRiskLabel]
    /// The main kind, which the offer's button names.
    let kind: PainKind
    /// Whether the offer of a notification shows, and whether its button is on.
    let offer: Offer
    /// Whether the risks shown are being worked out again, and it is taking a while.
    let isUpdating: Bool
    /// What the offer's button does.
    let notify: () -> Void
    // The same gaps as the trend's above it, growing with the text.
    @ScaledMetric(relativeTo: .body) private var lineSpacing: CGFloat = 8
    @ScaledMetric(relativeTo: .title) private var messageSpacing: CGFloat = 12
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Whether the offer of a notification shows.
    enum Offer: Equatable {
        /// It doesn't.
        case none
        /// It shows, its button on.
        case shown
        /// It shows, its button off while the system asks.
        case asking
    }

    var body: some View {
        VStack(spacing: messageSpacing) {
            VStack(spacing: lineSpacing) {
                // Beside the title it squeezes three words into three lines at the accessibility
                // sizes, so there it goes above.
                titleLayout {
                    if let symbolName = label.symbolName {
                        Image(systemName: symbolName)
                            .accessibilityHidden(true)
                    }
                    Text(label.title)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.largeTitleBold)
                .foregroundStyle(Color.textPrimary)
                ForEach(label.details, id: \.self) { detail in
                    Text(detail)
                        .font(.bodyRegular)
                        .foregroundStyle(Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(label.accessibilityLabel)
            .accessibilityIdentifier("migraineRisk")
            if isUpdating {
                Text("Updating…")
                    .font(.bodyRegular)
                    .foregroundStyle(Color.textSecondary)
                    .accessibilityIdentifier("riskUpdating")
            }
            if !others.isEmpty {
                VStack(spacing: lineSpacing) {
                    ForEach(others, id: \.text) { other in
                        otherKindLine(other)
                    }
                }
            }
            if offer != .none {
                notificationOffer
            }
        }
        .multilineTextAlignment(.center)
    }

    // Smaller than the main kind's title, so the risk the screen is for stands out, and as large as a
    // section's heading, so each still reads at a glance.
    private func otherKindLine(_ other: KindRiskLabel) -> some View {
        titleLayout {
            if let symbolName = other.symbolName {
                Image(systemName: symbolName)
                    .accessibilityHidden(true)
            }
            Text(other.text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.title2Regular)
        .foregroundStyle(Color.textPrimary)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(other.accessibilityLabel)
        .accessibilityIdentifier("otherKindRisk")
    }

    private var titleLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: lineSpacing)) : AnyLayout(HStackLayout(spacing: lineSpacing))
    }

    // The reason comes before the system's sheet, in plain words, so the person knows what they're
    // allowing; the sheet itself can't say it.
    private var notificationOffer: some View {
        VStack(spacing: lineSpacing) {
            Text("Get a notification when the risk turns high, once a day at most.")
                .font(.bodyRegular)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Button(action: notify) {
                Text("Notify me")
                    .font(.title2Bold)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .tint(Color.actionSecondary)
            .controlSize(.large)
            .disabled(offer == .asking)
            // Every kind's risk notifies, so with more than one the label names none.
            .accessibilityLabel(others.isEmpty ? "Notify me when the \(kind.name) risk turns high" : "Notify me when a risk turns high")
            .accessibilityIdentifier("notifyMe")
        }
    }
}
