import SwiftUI

/// The button that opens the sheet asking which kind of pain to log.
struct WatchAnotherKindButton: View {
    /// Opens the sheet.
    let open: () -> Void
    @WatchScaledMinimum(44, relativeTo: .title3) private var minimumHeight

    // Spelled out, as the private height would make the memberwise one private.
    init(open: @escaping () -> Void) {
        self.open = open
    }

    var body: some View {
        Button(action: open) {
            Text("Log another kind of pain")
                .font(.watchWords)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: minimumHeight)
        }
        .buttonStyle(.bordered)
        .accessibilityLabel("Log another kind of pain")
        .accessibilityHint("Asks which kind, then logs it, starting now.")
        .accessibilityIdentifier("logAnotherKind")
    }
}
