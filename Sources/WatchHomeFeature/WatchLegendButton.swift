import SwiftUI

/// The button that opens the legend, what each symbol on the watch means, over the screen. It logs
/// nothing.
struct WatchLegendButton: View {
    // The screen's state, not this view's, as ViewInspector reads only the state of the view it inspects.
    /// Whether the legend covers the screen.
    @Binding var isShowing: Bool
    let legend: WatchLegend
    /// The least the button is tall, at the person's text size.
    let minHeight: CGFloat

    var body: some View {
        Button {
            isShowing = true
        } label: {
            Text("What the symbols mean")
                .font(.watchWords)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: minHeight)
        }
        .buttonStyle(.bordered)
        .accessibilityLabel("What the symbols mean")
        .accessibilityIdentifier("symbolLegend")
        .sheet(isPresented: $isShowing) {
            WatchLegendView(legend: legend)
        }
    }
}
