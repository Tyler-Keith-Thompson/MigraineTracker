import SwiftUI

// A line on the screen rather than a banner over it: a banner covers what the person is looking at,
// goes before a slow reader is done with it, or needs a tap to put away. A check mark beside the words
// rather than a color alone, as a level's badge pairs its symbol with its words.
/// What a change ended in, said where the person made it: that a save, an edit, a removal or a pick
/// is done, in the regular body font beside a check mark in `Color.front`. It wraps rather than
/// truncates, holds to the readable width, and reads as one item to VoiceOver.
///
/// A screen shows it once the save has ended, never before, and until the person's next action there
/// or until they leave the screen; it asks for no tap. The screen has VoiceOver say the same words as
/// they appear, through the `Announcements` module. A change that failed is said in words in
/// `Color.signal` in the same place instead, and announced too.
public struct SavedNote: View {
    private let words: String
    @ScaledSpacing(.withinItem) private var symbolSpacing

    /// A note that reads `words`.
    ///
    /// - Parameter words: What was done, naming it: "Changed to joint pain", "Hunch saved".
    public init(_ words: String) {
        self.words = words
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: symbolSpacing) {
            // Decoration: the words say it is done.
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Color.front)
                .accessibilityHidden(true)
            Text(words)
                .foregroundStyle(Color.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.bodyRegular)
        .accessibilityElement(children: .combine)
        .leadingReadableWidth()
    }
}
