import DesignSystem
import MigraineLog
import MigrainePrediction
import RiskWords
import SwiftUI

// The level and a line of why, as a glance needs; the span, the full match, how sure and the other
// kinds go to the screen's details (HomeDetails), so the screen's job fits on one screen. VoiceOver
// still hears the whole risk at the badge, as one sentence, so the details' words of it are hidden
// from it there rather than said twice.
/// The risk under the home screen's pressure: the main kind's level as a badge with the reason under
/// it in a line, one sentence for VoiceOver; while the risks are worked out again and it takes a
/// while, "Updating…"; and, while the person hasn't been asked or dismissed it, a row offering to
/// notify them when a risk turns high, then in its place what they answered, or under it that asking
/// didn't work.
struct MigraineRiskView: View {
    /// What the view shows and speaks of the main kind's risk.
    let label: MigraineRiskLabel
    /// The main kind, which the offer's button names.
    let kind: PainKind
    /// Whether the offer's button names the kind: only while it is the one kind logged, as every
    /// kind's risk notifies.
    let offerNamesAKind: Bool
    /// Whether the offer of a notification shows, and whether its button is on.
    let offer: Offer
    /// Whether the risks shown are being worked out again, and it is taking a while.
    let isUpdating: Bool
    /// Whether the reason is told in full, the span, the whole match and how sure, as a regular
    /// width's card shows it with no details to open; otherwise the line of reason alone.
    let inFull: Bool
    /// What the offer's button does.
    let notify: () -> Void
    /// What the offer's dismiss button does.
    let dismiss: () -> Void
    @ScaledSpacing(.withinItem) private var lineSpacing
    @ScaledSpacing(.betweenItems) private var itemSpacing
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Whether the offer of a notification shows.
    enum Offer: Equatable {
        /// It doesn't.
        case none
        /// It shows, its button on.
        case shown
        /// It shows, its button off while the system asks.
        case asking
        /// The person allowed notifications, which these words say in its place.
        case allowed(String)
        /// The person refused, and these words say where to allow them in its place.
        case refused(String)
        /// It shows, its button on, over these words that asking didn't work.
        case failed(String)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: itemSpacing) {
            VStack(alignment: .leading, spacing: lineSpacing) {
                title
                ForEach(reason, id: \.self) { line in
                    Text(line)
                        .font(reasonFont.monospacedDigit())
                        .foregroundStyle(Color.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(label.accessibilityLabel)
            .accessibilityIdentifier("migraineRisk")
            if isUpdating {
                InlineNote("Updating…")
                    .accessibilityIdentifier("riskUpdating")
            }
            switch offer {
            case .none:
                EmptyView()
            case .shown, .asking:
                notificationOffer
            case .allowed(let words):
                SavedNote(words)
                    .accessibilityIdentifier("notifyMeAllowed")
            case .refused(let words):
                InlineNote(words)
                    .accessibilityIdentifier("notifyMeRefused")
            case .failed(let words):
                notificationOffer
                Text(words)
                    .font(.bodyRegular)
                    .foregroundStyle(Color.signal)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("notifyMeFailed")
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // In full only where there is more than the line: a label waiting for a model holds its words
    // in the line alone.
    private var reason: [String] {
        inFull && !label.details.isEmpty ? label.details : label.summary
    }

    // The full reason reads as the details' lines do; the line alone is a note under the badge.
    private var reasonFont: Font {
        inFull ? .bodyRegular : .footnoteRegular
    }

    // A badge only for a level: what the section waits for is words to read, not a state to glance at.
    @ViewBuilder private var title: some View {
        if let level = label.level {
            RiskBadge(label.title, symbolName: level.symbolName, tone: level.tone)
        } else {
            Text(label.title)
                .font(.bodyEmphasized)
                .foregroundStyle(Color.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // A row rather than a paragraph and a full-width button: it offers once, says why in a line, and
    // can be waved away for good. The reason comes before the system's sheet, so the person knows
    // what they're allowing; the sheet itself can't say it.
    private var notificationOffer: some View {
        offerRow
            .padding(.leading, .betweenItems)
            .padding(.vertical, .withinItem)
            .background(RoundedRectangle(cornerRadius: Radius.choice, style: .continuous).fill(Color.frontTint))
    }

    // Beside the words, or at the accessibility sizes the dismissal beside them and "Notify me" on a
    // row of its own under them: the dismissal's 44 points and the capsule's padding grow with the
    // text, so the two buttons don't fit on one row there, and "Notify me" would break mid-word.
    @ViewBuilder private var offerRow: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: itemSpacing) {
                HStack(alignment: .top, spacing: itemSpacing) {
                    offerWords
                    dismissButton
                }
                notifyButton
            }
        } else {
            HStack(alignment: .center, spacing: itemSpacing) {
                offerWords
                notifyButton
                dismissButton
            }
        }
    }

    private var offerWords: some View {
        Text("Let Headfront ask how you are when your risk is high, once a day at most.")
            .font(.footnoteRegular)
            .foregroundStyle(Color.inkMuted)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var notifyButton: some View {
        Button("Notify me", action: notify)
            .buttonStyle(.compact)
            .disabled(offer == .asking)
            .accessibilityLabel(
                offerNamesAKind ? "Let Headfront ask when your \(kind.name) risk is high" : "Let Headfront ask when your risk is high"
            )
            .accessibilityIdentifier("notifyMe")
    }

    private var dismissButton: some View {
        Button(action: dismiss) {
            Image(systemName: "xmark")
        }
        .buttonStyle(.icon)
        .disabled(offer == .asking)
        .accessibilityLabel("Don't offer notifications again")
        .accessibilityIdentifier("dismissNotifyMe")
    }
}

extension RiskLevel {
    /// The badge's tone for this level.
    fileprivate var tone: RiskBadge.Tone {
        switch self {
        case .low: .low
        case .moderate: .moderate
        case .high: .high
        }
    }
}
