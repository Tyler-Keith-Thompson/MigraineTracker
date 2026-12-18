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
enum PainMarkStyle: CaseIterable, Hashable {
    case migraine
    case headache
    case jointPain
    case backPain
    /// Every kind the person named.
    case other

    /// The style of `category`.
    init(_ category: PainKind.Category) {
        switch category.kind {
        case .migraine: self = .migraine
        case .headache: self = .headache
        case .jointPain: self = .jointPain
        case .backPain: self = .backPain
        case .other: self = .other
        }
    }

    /// The color of the style's marks.
    var color: Color {
        switch self {
        case .migraine: .chartMarker
        case .headache: .chartMarkerHeadache
        case .jointPain: .chartMarkerJointPain
        case .backPain: .chartMarkerBackPain
        case .other: .chartMarkerOther
        }
    }

    // The plus for the kinds the person named rather than the pentagon, which at the size of a mark
    // reads as the migraines' circle; the asterisk thins to lines like the dashes it sits on.
    /// The symbol at the top of the style's marks.
    var symbol: BasicChartSymbolShape {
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
struct PainMarkSymbol: View {
    /// The style whose symbol it draws.
    let style: PainMarkStyle
    @ScaledMetric(relativeTo: .title2) private var size: CGFloat = 16

    var body: some View {
        style.symbol
            .fill(style.color)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
