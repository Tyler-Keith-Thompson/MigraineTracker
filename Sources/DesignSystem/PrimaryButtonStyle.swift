import SwiftUI

/// The style of a screen's one main action: full width, a capsule filled with `Color.front`, its
/// label in the section heading font, at least 56 points tall and growing with the text.
///
/// Use it once a screen, for the thing the screen is for, such as logging a migraine. Pinned under
/// what scrolls, its area takes `pinnedActionWidth()`, so in a regular width it keeps to the readable
/// width, centered.
public struct PrimaryButtonStyle: ButtonStyle {
    /// The style.
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        CapsuleButton(configuration: configuration, look: .filled, minimumHeight: 56, relativeTo: .title3)
            .font(.sectionHeading)
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    /// The style of a screen's one main action.
    public static var primary: PrimaryButtonStyle { PrimaryButtonStyle() }
}
