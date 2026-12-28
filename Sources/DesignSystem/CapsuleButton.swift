import SwiftUI

// One body for the primary, secondary, compact and destructive styles, which differ only in their
// colors and width, so they keep one shape, one pressed and disabled look.
// The corners are half the button's least height rather than a Capsule's half of its height: a label
// that wraps at the largest text sizes makes the button tall, and a capsule's ends would then curve
// into its words. Circular rather than continuous corners: at half the height, continuous ones flatten
// into straight ends.
/// A button of a capsule's shape, filled or outlined in one color, as wide as it is given or as its
/// words.
struct CapsuleButton: View {
    /// How the button is drawn.
    enum Look {
        /// A fill of `Color.front` with its label in `Color.onFront`.
        case filled
        /// A fill of `Color.frontTint` with its label in `Color.front`, as clear while the button is off:
        /// it says what the last tap did rather than offering another.
        case confirming
        /// An outline in `color`, with its label in the same color.
        case outlined(Color)
    }

    /// How wide the button is.
    enum Width {
        /// As wide as it is given.
        case full
        /// As wide as its words, and at least as wide as it is tall.
        case fitted
    }

    let configuration: ButtonStyleConfiguration
    let look: Look
    let width: Width
    @ScaledMinimum private var minimumHeight: CGFloat
    @ScaledSpacing(.betweenItems) private var verticalPadding
    @ScaledSpacing(.betweenGroups) private var horizontalPadding
    @Environment(\.isEnabled) private var isEnabled

    /// A button drawn as `look`, `width` wide, at least `minimumHeight` points tall at the default
    /// text size, growing with the text as `textStyle` does and never under 44.
    init(
        configuration: ButtonStyleConfiguration,
        look: Look,
        width: Width = .full,
        minimumHeight: CGFloat,
        relativeTo textStyle: Font.TextStyle
    ) {
        self.configuration = configuration
        self.look = look
        self.width = width
        _minimumHeight = ScaledMinimum(minimumHeight, relativeTo: textStyle)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: minimumHeight / 2, style: .circular)
        configuration.label
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(foreground)
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
            .frame(minWidth: minimumHeight, maxWidth: width == .full ? .infinity : nil, minHeight: minimumHeight)
            .background {
                switch look {
                case .filled: shape.fill(Color.front)
                case .confirming: shape.fill(Color.frontTint)
                case .outlined: EmptyView()
                }
            }
            .overlay {
                if case .outlined(let color) = look {
                    shape.strokeBorder(color, lineWidth: 1.5)
                }
            }
            .contentShape(shape)
            .opacity(opacity)
    }

    private var foreground: Color {
        switch look {
        case .filled: .onFront
        case .confirming: .front
        case .outlined(let color): color
        }
    }

    // WCAG exempts a control that is off from its contrast, and the faded look says it is off.
    // A confirming one is off too, but is there to be read.
    private var opacity: Double {
        if case .confirming = look { return 1 }
        if !isEnabled { return 0.45 }
        return configuration.isPressed ? 0.75 : 1
    }
}
