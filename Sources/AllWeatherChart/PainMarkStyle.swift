import Charts
import DesignSystem
import MigraineLog
import SwiftUI

// One style for every kind the person named rather than one each: a palette and a set of symbols
// can't grow with names typed in, and past five, colors and shapes stop reading apart. The names
// themselves tell those kinds apart in the key and the list.
/// How the history screen marks a category of pain: the color and the symbol its marks on the
/// charts, its row in the list and its entry in the key share, so each kind reads apart by its
/// shape as well as its color.
package enum PainMarkStyle: CaseIterable, Hashable {
    case migraine
    case headache
    case jointPain
    case backPain
    /// Every kind the person named.
    case other

    // Fixed rather than scaled: a mark's symbol stands for its kind, which the key names in text that
    // grows, and a symbol grown with the text would hide the line under it.
    /// How wide and tall the symbol over a mark on a chart is, in points.
    package static let symbolSize: CGFloat = 10

    /// The style of `category`.
    package init(_ category: PainKind.Category) {
        switch category.kind {
        case .migraine: self = .migraine
        case .headache: self = .headache
        case .jointPain: self = .jointPain
        case .backPain: self = .backPain
        case .other: self = .other
        }
    }

    /// The color of the style's marks.
    package var color: Color {
        switch self {
        case .migraine: .signal
        case .headache: .chartMarkerHeadache
        case .jointPain: .chartMarkerJointPain
        case .backPain: .chartMarkerBackPain
        case .other: .chartMarkerOther
        }
    }

    // The plus for the kinds the person named rather than the pentagon, which at the size of a mark
    // reads as the migraines' circle; the asterisk thins to lines like the dashes it sits on.
    /// The symbol at the top of the style's marks.
    package var symbol: BasicChartSymbolShape {
        switch self {
        case .migraine: .circle
        case .headache: .square
        case .jointPain: .triangle
        case .backPain: .diamond
        case .other: .plus
        }
    }
}

/// A kind's symbol in its color, beside the words that name the kind: in a row of the list, in the
/// key and on the filter's buttons. It only decorates, so VoiceOver passes over it.
package struct PainMarkSymbol: View {
    /// The style whose symbol it draws.
    package let style: PainMarkStyle

    /// The symbol of `style`.
    package init(style: PainMarkStyle) {
        self.style = style
    }
    @ScaledMetric(relativeTo: .title2) private var size: CGFloat = 16

    package var body: some View {
        style.symbol
            .fill(style.color)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
