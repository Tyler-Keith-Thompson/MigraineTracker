import DesignSystem
import MigraineLog
import SwiftUI

/// The top of the Notifications page: what happens when the risk of the person's main kind of pain
/// turns high, a question or, once its day-ahead predictions are right 9 times in 10, a warning ahead,
/// with how right they have been so far; then, once another kind is logged, a short line for each.
struct NotificationStatusSection: View {
    /// Where the read of each kind's precision stands.
    let step: DayAheadPrecisionStep
    /// The kind of pain the person logs most, which the sentence names.
    let mainKind: PainKind
    @ScaledSpacing(.betweenItems) private var rowSpacing
    @ScaledSpacing(.withinItem) private var lineSpacing

    var body: some View {
        VStack(alignment: .leading, spacing: rowSpacing) {
            Text(step.words(mainKind: mainKind))
                .font(.bodyRegular)
                .foregroundStyle(Color.ink)
                .fixedSize(horizontal: false, vertical: true)
                .leadingReadableWidth()
                .accessibilityIdentifier("notificationStatus")
            let others = step.otherKinds(besides: mainKind)
            if !others.isEmpty {
                VStack(alignment: .leading, spacing: lineSpacing) {
                    ForEach(others, id: \.kind) { standing in
                        InlineNote(standing.words)
                            .leadingReadableWidth()
                    }
                }
                .accessibilityIdentifier("notificationStatusOtherKinds")
            }
        }
    }
}
