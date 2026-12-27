import SwiftUI
import WatchTransfer

/// What each symbol on the watch's screen and complications means, in two named groups and the two marks
/// that are neither, a row each: the symbol in its color, beside its meaning. It only explains.
struct WatchLegendView: View {
    let legend: WatchLegend
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: WatchSpacing.betweenGroups) {
                group(legend.pressure)
                group(legend.risk)
                rows(legend.others)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // The screen that opens this centers its words, which a sheet takes on.
            .multilineTextAlignment(.leading)
        }
        // Opaque, as the log button's blue would otherwise show through behind the words.
        .presentationBackground(.black)
        .preferredColorScheme(.dark)
        .accessibilityIdentifier("symbolLegendScreen")
    }

    private func group(_ group: WatchLegend.Group) -> some View {
        VStack(alignment: .leading, spacing: WatchSpacing.betweenItems) {
            Text(group.title)
                .font(.watchWords)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            rows(group.rows)
        }
    }

    private func rows(_ rows: [WatchLegend.Row]) -> some View {
        // Further apart where each symbol stands over its words, so it reads as theirs and not the row
        // above's.
        VStack(alignment: .leading, spacing: dynamicTypeSize.isAccessibilitySize ? WatchSpacing.betweenGroups : WatchSpacing.betweenItems) {
            ForEach(rows) { WatchLegendRow(row: $0) }
        }
    }
}

/// One symbol of the legend and its meaning, one element to VoiceOver.
struct WatchLegendRow: View {
    let row: WatchLegend.Row
    // One column for every symbol, so the meanings line up, growing with the text.
    @ScaledMetric(relativeTo: .title3) private var markWidth: CGFloat = 30
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Group {
            // Over the words at the accessibility sizes, where a column beside them would leave too
            // little width for a word.
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: WatchSpacing.withinItem) {
                    mark
                    words
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: WatchSpacing.betweenItems) {
                    mark
                        .frame(minWidth: markWidth)
                    words
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.accessibilityLabel)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(row.title)
                .font(.watchWords)
                .fixedSize(horizontal: false, vertical: true)
            if let detail = row.detail {
                Text(detail)
                    .font(.watchNote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var mark: some View {
        Group {
            if let symbolName = row.mark.symbolName {
                Image(systemName: symbolName)
            } else {
                Text(PressureReport.placeholder)
            }
        }
        .font(.watchAction)
        .foregroundStyle(row.mark.color)
        .accessibilityHidden(true)
    }
}

extension WatchLegend.Row.Mark {
    /// The color the screen and the complications draw the mark in.
    fileprivate var color: Color {
        switch self {
        case .trend(let trend): trend.color
        case .risk(let level): level.color
        case .staleWeather, .noReport: .primary
        }
    }
}
