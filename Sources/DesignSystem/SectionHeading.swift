import SwiftUI

/// The heading over a section of a screen, in the section heading font and `Color.ink`, leading, and
/// a header to VoiceOver.
public struct SectionHeading: View {
    private let title: String

    /// A heading that reads `title`.
    ///
    /// - Parameter title: The heading's words, in sentence case.
    public init(_ title: String) {
        self.title = title
    }

    public var body: some View {
        Text(title)
            .font(.sectionHeading)
            .foregroundStyle(Color.ink)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}
