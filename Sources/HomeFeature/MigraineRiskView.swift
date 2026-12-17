import DesignSystem
import SwiftUI

/// The migraine risk under the home screen's pressure: the level in large type with a symbol, what
/// it is for and what decided it under it, all of it one sentence for VoiceOver, and, while the
/// person hasn't been asked, an offer to notify them when it turns high.
struct MigraineRiskView: View {
    /// What the view shows and speaks.
    let label: MigraineRiskLabel
    /// Whether the offer of a notification shows, and whether its button is on.
    let offer: Offer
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
            if offer != .none {
                notificationOffer
            }
        }
        .multilineTextAlignment(.center)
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
            .accessibilityLabel("Notify me when the migraine risk turns high")
            .accessibilityIdentifier("notifyMe")
        }
    }
}
