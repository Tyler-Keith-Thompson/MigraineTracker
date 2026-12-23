import SwiftUI

// Full width only where a page offers two equal choices, one over the other (the onboarding's
// analytics page); a lesser action beside a screen's main one is CompactButtonStyle.
/// The style of one of two equal choices on a page: full width, a capsule outlined in `Color.front`
/// with its label in the same color, at least 48 points tall and growing with the text.
public struct SecondaryButtonStyle: ButtonStyle {
    /// The style.
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        CapsuleButton(configuration: configuration, look: .outlined(.front), minimumHeight: 48, relativeTo: .headline)
            .font(.bodyEmphasized)
    }
}

extension ButtonStyle where Self == SecondaryButtonStyle {
    /// The style of one of two equal choices on a page.
    public static var secondary: SecondaryButtonStyle { SecondaryButtonStyle() }
}
