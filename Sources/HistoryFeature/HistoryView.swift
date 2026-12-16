import DesignSystem
import SwiftUI

/// The history screen, where the pressure readings and the migraines the app has recorded will
/// show.
///
/// For now it says so in large plain words; it holds no data yet.
public struct HistoryView: View {
    // The gaps grow with the text; the side margin stays fixed, since a margin that grew would
    // squeeze the largest text sizes into a narrow column.
    private let margin: CGFloat = 24
    @ScaledMetric(relativeTo: .largeTitle) private var spacing: CGFloat = 24

    /// The screen.
    public init() { }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: spacing) {
                Image(systemName: "chart.bar.fill")
                    .font(.largeTitleBold)
                    .imageScale(.large)
                    .foregroundStyle(Color.actionPrimary)
                    .accessibilityHidden(true)

                Text("History")
                    .font(.largeTitleBold)
                    .foregroundStyle(Color.textPrimary)
                    .accessibilityAddTraits(.isHeader)

                Text("""
                    Your pressure history and your migraines will show here, so you can see how the \
                    pressure changed before each one.
                    """)
                    .font(.title2Regular)
                    .foregroundStyle(Color.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(margin)
            // The header above names the screen where it stands alone; this names it wherever a
            // navigation container hosts it.
            .navigationTitle("History")
        }
    }
}
