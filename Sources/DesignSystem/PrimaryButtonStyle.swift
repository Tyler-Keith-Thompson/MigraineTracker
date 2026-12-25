import SwiftUI

/// The style of a screen's one main action: full width, a capsule filled with `Color.front`, its
/// label in the section heading font, at least 56 points tall and growing with the text.
///
/// Use it once a screen, for the thing the screen is for, such as logging a migraine. Pinned under
/// what scrolls, its area takes `pinnedActionWidth()`, so in a regular width it keeps to the readable
/// width, centered.
///
/// `primary(isConfirming: true)` is the look of a button that says what the tap on it just did, such
/// as when it logged a migraine: a tint of the front blue with its label in the front blue, as clear
/// while the button is disabled, so it reads as an answer rather than a button that is off. One style
/// with two looks, so a button that goes from one to the other stays the same button, and VoiceOver
/// stays on it.
public struct PrimaryButtonStyle: ButtonStyle {
    private let isConfirming: Bool

    /// The style.
    ///
    /// - Parameter isConfirming: Whether the button says what the last tap on it did, rather than
    ///   offering a tap.
    public init(isConfirming: Bool = false) {
        self.isConfirming = isConfirming
    }

    public func makeBody(configuration: Configuration) -> some View {
        CapsuleButton(configuration: configuration, look: isConfirming ? .confirming : .filled, minimumHeight: 56, relativeTo: .title3)
            .font(.sectionHeading)
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    /// The style of a screen's one main action.
    public static var primary: PrimaryButtonStyle { PrimaryButtonStyle() }

    /// The style of a screen's one main action, or, once it is done, of the same button saying so.
    ///
    /// - Parameter isConfirming: Whether the button says what the last tap on it did, rather than
    ///   offering a tap.
    public static func primary(isConfirming: Bool) -> PrimaryButtonStyle {
        PrimaryButtonStyle(isConfirming: isConfirming)
    }
}
