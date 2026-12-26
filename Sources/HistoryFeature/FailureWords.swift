import DesignSystem
import SwiftUI

/// That a change or a deletion in the history's log failed, where the person asked for it: body text
/// in `Color.signal`, wrapping, held to the readable width in a regular width.
struct FailureWords: View {
    private let words: String

    /// The failure `words` say.
    init(_ words: String) {
        self.words = words
    }

    var body: some View {
        Text(words)
            .font(.bodyRegular)
            .foregroundStyle(Color.signal)
            .fixedSize(horizontal: false, vertical: true)
            .leadingReadableWidth()
    }
}
