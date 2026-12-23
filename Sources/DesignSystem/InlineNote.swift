import SwiftUI

/// A note beside the content, in the footnote font and `Color.inkMuted`: when it was read, that
/// something is on its way, why something doesn't show. It wraps rather than truncates.
public struct InlineNote: View {
    private let text: String

    /// A note that reads `text`.
    ///
    /// - Parameter text: The note's words.
    public init(_ text: String) {
        self.text = text
    }

    public var body: some View {
        Text(text)
            .font(.footnoteRegular)
            .foregroundStyle(Color.inkMuted)
            .fixedSize(horizontal: false, vertical: true)
    }
}
