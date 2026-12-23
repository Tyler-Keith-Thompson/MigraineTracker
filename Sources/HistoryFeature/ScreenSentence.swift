import DesignSystem
import SwiftUI

/// One of the history screens' sentences in place of what they can't show: body text in ink,
/// wrapping, held to the readable width from the leading edge in a regular width.
struct ScreenSentence: View {
    private let words: String

    /// The sentence `words`.
    init(_ words: String) {
        self.words = words
    }

    var body: some View {
        Text(words)
            .font(.bodyRegular)
            .foregroundStyle(Color.ink)
            .fixedSize(horizontal: false, vertical: true)
            .leadingReadableWidth()
    }
}
