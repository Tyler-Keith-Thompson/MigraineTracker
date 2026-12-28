import SwiftUI

/// The button that opens the legend, what each symbol on the watch means, over the screen. It logs
/// nothing.
struct WatchLegendButton: View {
    /// Opens the legend.
    let open: () -> Void
    @WatchScaledMinimum(44, relativeTo: .title3) private var minimumHeight

    // Spelled out, as the private height would make the memberwise one private.
    init(open: @escaping () -> Void) {
        self.open = open
    }

    var body: some View {
        Button(action: open) {
            Text("What the symbols mean")
                .font(.watchWords)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: minimumHeight)
        }
        .buttonStyle(.bordered)
        .accessibilityLabel("What the symbols mean")
        .accessibilityIdentifier("symbolLegend")
    }
}
