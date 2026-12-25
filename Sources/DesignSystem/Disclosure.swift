import SwiftUI

// The content slides down from under its label inside a frame that clips, so the frame's height
// grows and shrinks with the motion and the content, offset by its own height as it comes and goes,
// never draws over the label or the rows above. A move alone, unclipped, slides a tall block up over
// the label as it closes. Rejected: the system's DisclosureGroup, whose chevron and label are its
// own, whose motion can't be changed, and whose content a view test opens through its own API alone.
/// A label that opens and closes what is under it, with a chevron beside it that turns as it opens.
///
/// The label is one button, at least 44 points tall, which VoiceOver reads with the value "Shown" or
/// "Hidden". The content is made only while open, so a closed disclosure holds nothing to read or
/// find; give it a top padding of its own, so a closed disclosure leaves no gap under the label. It
/// slides down from under the label as it opens and back up as it closes, or appears and goes at
/// once under Reduce Motion. A label of several lines can put the chevron under it at the
/// accessibility text sizes, so the lines keep the width.
public struct Disclosure<Label: View, Content: View>: View {
    @Binding private var isExpanded: Bool
    private let hint: String?
    private let identifier: String
    private let stacksAtAccessibilitySizes: Bool
    private let label: Label
    private let content: Content
    @ScaledSpacing(.withinItem) private var spacing
    @ScaledMetric(relativeTo: .headline) private var minimumHeight: CGFloat = 44
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// A disclosure of `content` under `label`.
    ///
    /// - Parameters:
    ///   - isExpanded: Whether the content shows; the label's button toggles it.
    ///   - hint: What tapping the label does, for VoiceOver, or `nil` for none.
    ///   - identifier: The label button's accessibility identifier.
    ///   - stacksAtAccessibilitySizes: Whether the chevron goes under the label, rather than beside
    ///     it, at the accessibility text sizes.
    ///   - content: What opens under the label, made only while open.
    ///   - label: What the button reads, styled by the caller; the chevron goes beside it.
    public init(
        isExpanded: Binding<Bool>,
        hint: String? = nil,
        identifier: String,
        stacksAtAccessibilitySizes: Bool = false,
        @ViewBuilder content: () -> Content,
        @ViewBuilder label: () -> Label
    ) {
        _isExpanded = isExpanded
        self.hint = hint
        self.identifier = identifier
        self.stacksAtAccessibilitySizes = stacksAtAccessibilitySizes
        self.content = content()
        self.label = label()
    }

    public var body: some View {
        let motion = DisclosureMotion(reduceMotion: reduceMotion)
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(motion.animation) {
                    isExpanded.toggle()
                }
            } label: {
                layout {
                    label
                    DisclosureChevron(isExpanded: isExpanded)
                }
                .frame(maxWidth: .infinity, minHeight: minimumHeight, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(DisclosureButtonStyle())
            // A stack short of height takes it from its children that can shrink, and a button's
            // frame can, drawing its wrapped lines over the content under it. Its own height, always.
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityValue(isExpanded ? "Shown" : "Hidden")
            .accessibilityHint(hint ?? "")
            .accessibilityIdentifier(identifier)
            ZStack(alignment: .top) {
                if isExpanded {
                    content
                        .transition(motion.transition)
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .clipped()
        }
    }

    private var layout: AnyLayout {
        stacksAtAccessibilitySizes && dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: spacing))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: spacing))
    }
}

/// How a ``Disclosure``'s content comes and goes: sliding from under its label, or at once under
/// Reduce Motion.
package enum DisclosureMotion: Equatable {
    /// The content slides down from under the label, and back up, as the height changes.
    case slide
    /// The content appears and goes at once.
    case still

    /// The motion Reduce Motion allows.
    ///
    /// - Parameter reduceMotion: Whether the person turned on Reduce Motion.
    package init(reduceMotion: Bool) {
        self = reduceMotion ? .still : .slide
    }

    /// The animation the change of openness runs in, or `nil` for none.
    package var animation: Animation? {
        switch self {
        case .slide: .smooth
        case .still: nil
        }
    }

    /// The content's transition as it comes and goes.
    package var transition: AnyTransition {
        switch self {
        case .slide: .move(edge: .top)
        case .still: .identity
        }
    }
}

// The chevron beside the label, pointing down while closed and up while open. VoiceOver hears the
// label and the button's value, so the chevron is hidden from it.
private struct DisclosureChevron: View {
    let isExpanded: Bool

    var body: some View {
        Image(systemName: "chevron.down")
            .font(.bodyRegular.weight(.semibold))
            .foregroundStyle(Color.front)
            .rotationEffect(.degrees(isExpanded ? 180 : 0))
            .accessibilityHidden(true)
    }
}

// The label as the caller styles it, dimmed while pressed.
private struct DisclosureButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.45)
    }
}
