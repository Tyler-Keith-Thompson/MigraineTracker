import DesignSystem
import SwiftUI

/// The dates at a line chart's two ends, under its left and right edges, for the accessibility
/// sizes, where the chart has no room to label its times.
package struct TimelineEnds: View {
    package let span: TimelineSpan

    /// The dates at the two ends of `span`.
    package init(span: TimelineSpan) {
        self.span = span
    }
    @ScaledSpacing(.withinItem) private var spacing

    package var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(span.domain.lowerBound.formatted(span.timeStyle))
            Spacer(minLength: spacing)
            Text(span.domain.upperBound.formatted(span.timeStyle))
        }
        .font(.footnoteRegular)
        .foregroundStyle(Color.inkMuted)
        .accessibilityHidden(true)
    }
}
