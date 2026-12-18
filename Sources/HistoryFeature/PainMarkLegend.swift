import DesignSystem
import MigraineLog
import SwiftUI

/// The key under the history's line charts: each kind of pain marked on them, by its symbol in its
/// color, while the marks tell kinds apart (``PainMarks/distinguishesKinds``); nothing otherwise, so
/// a log of migraines alone shows no key.
///
/// The kinds the person named share one symbol, and one line that names them all. VoiceOver reads
/// the key as one item: its title, then each kind.
struct PainMarkLegend: View {
    /// What the charts mark.
    let marks: PainMarks
    @ScaledMetric(relativeTo: .body) private var spacing: CGFloat = 8

    var body: some View {
        if marks.distinguishesKinds {
            VStack(alignment: .leading, spacing: spacing) {
                Text("Key to the marks")
                    .font(.bodyRegular)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(items, id: \.style) { item in
                    HStack(alignment: .firstTextBaseline, spacing: spacing) {
                        PainMarkSymbol(style: item.style)
                        Text(item.names)
                            .font(.bodyRegular)
                            .foregroundStyle(Color.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("painMarkLegend")
        }
    }

    /// A line of the key for each style marked, in the order the categories sort in.
    private var items: [Item] {
        let categories = PainKind.Category.present(in: marks.marked)
        return PainMarkStyle.allCases.compactMap { style in
            let names = categories.filter { PainMarkStyle($0) == style }.map(\.kind.title)
            return names.isEmpty ? nil : Item(style: style, names: names.joined(separator: ", "))
        }
    }
}

extension PainMarkLegend {
    /// One line of the key: a style, and the kinds marked with it.
    struct Item {
        let style: PainMarkStyle
        /// The kinds' titles: "Headache", or "Jaw, Sinus pain" for the kinds the person named.
        let names: String
    }
}
