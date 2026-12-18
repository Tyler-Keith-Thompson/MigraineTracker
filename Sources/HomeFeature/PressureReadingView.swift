import DesignSystem
import SwiftUI

/// A pressure reading in large type: the figure, its unit, where it came from and when.
struct PressureReadingView: View {
    /// The words the reading shows.
    let label: PressureReadingLabel
    @ScaledMetric(relativeTo: .body) private var lineSpacing: CGFloat = 8

    var body: some View {
        VStack(spacing: lineSpacing) {
            // At the largest text sizes the figure is wider than the screen: it takes the largest
            // of these that fits on one line, rather than wrap or truncate a digit.
            ViewThatFits(in: .horizontal) {
                figure(label.pressure)
                figure(label.pressure).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                figure(label.pressure).dynamicTypeSize(...DynamicTypeSize.large)
            }
            Text(label.unit)
                .font(.titleBold)
                .foregroundStyle(Color.textSecondary)
            if let source = label.source {
                Text(source)
                    .font(.bodyRegular)
                    .foregroundStyle(Color.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // Wraps rather than truncates at the largest text sizes, where the stack around it
            // would otherwise hold it to one line.
            Text(label.updated)
                .font(.bodyRegular)
                .foregroundStyle(Color.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label.accessibilityLabel)
        .accessibilityIdentifier("pressure")
    }

    private func figure(_ text: String) -> some View {
        Text(text)
            .displayFont()
            .foregroundStyle(Color.textPrimary)
    }
}
