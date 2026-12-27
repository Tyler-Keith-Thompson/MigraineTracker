import DesignSystem
import SwiftUI

/// That a hunch was kept, in its card or over the button while no card shows it: with a check mark, or
/// in the signal color when the insights couldn't be worked out again after it.
struct HunchKeptNote: View {
    /// Whether the insights shown are from before the hunch was kept.
    let isOutOfDate: Bool

    var body: some View {
        if isOutOfDate {
            HunchFailureWords(InsightsCopy.hunchKeptOutOfDate)
                .accessibilityIdentifier("hunchKeptOutOfDate")
        } else {
            SavedNote(InsightsCopy.hunchKept)
                .accessibilityIdentifier("hunchKept")
        }
    }
}

/// What went wrong with a hunch, where the person changed it.
struct HunchFailureWords: View {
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
