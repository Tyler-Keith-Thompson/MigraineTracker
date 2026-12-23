import SwiftUI

/// A screen's one figure, its reading: the number in the reading font, its unit smaller beside it on
/// the same baseline, and a note under them for each line of `notes`, all of it leading.
///
/// The number changes by rolling its digits, unless the person has asked to reduce motion. At the
/// largest text sizes, where the number and its unit are wider than the screen, the unit goes under
/// the number, and then the number takes the largest of a few smaller sizes that fits on one line,
/// rather than wrap or truncate a digit.
public struct ReadingView: View {
    private let figure: String
    private let unit: String
    private let notes: [String]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledSpacing(.withinItem) private var lineSpacing

    /// The reading `figure` in `unit`, with `notes` under it.
    ///
    /// - Parameters:
    ///   - figure: The number, as written for the person's locale: "29.92".
    ///   - unit: The unit's symbol: "inHg".
    ///   - notes: Lines under the number, such as where it came from and when.
    public init(_ figure: String, unit: String, notes: [String] = []) {
        self.figure = figure
        self.unit = unit
        self.notes = notes
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: lineSpacing) {
            ViewThatFits(in: .horizontal) {
                beside
                under
                under.dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                under.dynamicTypeSize(...DynamicTypeSize.large)
            }
            ForEach(notes, id: \.self) { note in
                InlineNote(note)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var beside: some View {
        HStack(alignment: .firstTextBaseline, spacing: lineSpacing) {
            number
            unitText
        }
    }

    private var under: some View {
        VStack(alignment: .leading, spacing: 0) {
            number
            unitText
        }
    }

    private var number: some View {
        Text(figure)
            .readingFont()
            .foregroundStyle(Color.ink)
            .contentTransition(reduceMotion ? .identity : .numericText())
            .fixedSize()
    }

    private var unitText: some View {
        Text(unit)
            .font(.sectionHeading)
            .foregroundStyle(Color.inkMuted)
            .fixedSize()
    }
}
