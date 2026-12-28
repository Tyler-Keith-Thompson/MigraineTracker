import SwiftUI

/// The button that opens the legend, what each symbol on the watch means, over the screen. It logs
/// nothing.
struct WatchLegendButton: View {
    /// The least the button is tall, at the person's text size.
    let minHeight: CGFloat
    /// Opens the legend.
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            Text("What the symbols mean")
                .font(.watchWords)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: minHeight)
        }
        .buttonStyle(.bordered)
        .accessibilityLabel("What the symbols mean")
        .accessibilityIdentifier("symbolLegend")
    }
}
