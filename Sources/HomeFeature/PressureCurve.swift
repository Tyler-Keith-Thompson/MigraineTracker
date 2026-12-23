import DesignSystem
import SwiftUI

// The sparkline's own shapes drawn as large as the screen leaves, over the isobars spread down the
// whole of it, so in a regular width the day reads as a weather map rather than a glyph. Room is
// kept above and below the line for a line of words, so a mark over the day's high or under its
// low stays inside the frame and never sits on the line. Hidden from VoiceOver, as the sparkline is:
// the trend's sentences over it say the same in words.
/// Home's day of pressure in a regular width: the weather's line and the forecast's dashes over
/// faint isobars, as tall as it is given, with words on it at the day's start, now and the
/// forecast's turn.
struct PressureCurve: View {
    /// The day the curve draws.
    let sparkline: PressureSparkline
    /// The words on it.
    let labels: PressureCurveLabels
    // A line of caption text and the gap to it, above and below the line.
    @ScaledMetric(relativeTo: .caption) private var labelRoom = Self.labelRoom

    /// The room kept above and below the line for its words at the default text size, which grows
    /// with the caption text; a column the curve fills adds it twice to the line's least height.
    static let labelRoom: CGFloat = 24
    @ScaledSpacing(.withinItem) private var labelGap

    var body: some View {
        GeometryReader { geometry in
            let plotSize = CGSize(width: geometry.size.width, height: max(geometry.size.height - 2 * labelRoom, 0))
            let plot = SparklinePlot(size: plotSize, times: sparkline.xDomain, pressures: sparkline.yDomain)
            ZStack(alignment: .topLeading) {
                IsobarContours(sparkline: sparkline)
                sparkline.curve(in: plotSize)
                    .frame(width: plotSize.width, height: plotSize.height)
                    .offset(y: labelRoom)
                CurveLabelLayout(gap: labelGap) {
                    ForEach(labels.marks) { mark in
                        Text(mark.text)
                            .font(.captionRegular.monospacedDigit())
                            .foregroundStyle(Color.inkMuted)
                            .fixedSize()
                            .layoutValue(key: CurveLabelAnchor.self, value: anchor(of: mark.placement, in: plot))
                    }
                }
            }
        }
        .accessibilityHidden(true)
        .accessibilityIdentifier("pressureCurve")
    }

    /// Where `placement` puts a mark in the frame, the plot sitting `labelRoom` below its top.
    private func anchor(of placement: CurveMark.Placement, in plot: SparklinePlot) -> CurveLabelAnchor {
        switch placement {
        case .at(let point, let edge, let side): .at(plot.position(of: point).moved(down: labelRoom), edge, side)
        case .start: .start
        }
    }
}

extension CGPoint {
    fileprivate func moved(down distance: CGFloat) -> CGPoint {
        CGPoint(x: x, y: y + distance)
    }
}

/// Where a word on the curve goes.
enum CurveLabelAnchor: LayoutValueKey, Equatable {
    /// Over or under the point, centered on it or beside it.
    case at(CGPoint, CurveMark.Edge, CurveMark.Side)
    /// At the bottom of the leading edge.
    case start

    static let defaultValue = CurveLabelAnchor.start
}

// A Layout rather than `position(_:)`: a word is placed by its own size, centered on its point and
// held inside the frame, which only a layout learns before placing it.
/// The words on the curve, each at its anchor, held inside the bounds.
struct CurveLabelLayout: Layout {
    /// The gap between a word and its point.
    let gap: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            let origin: CGPoint = switch subview[CurveLabelAnchor.self] {
            case .at(let point, let edge, let side):
                CGPoint(x: side.leading(of: size.width, at: point.x, gap: gap), y: edge == .above ? point.y - gap - size.height : point.y + gap)
            case .start: CGPoint(x: 0, y: bounds.height - size.height)
            }
            let leading = min(max(origin.x, 0), max(bounds.width - size.width, 0))
            let top = min(max(origin.y, 0), max(bounds.height - size.height, 0))
            subview.place(at: CGPoint(x: bounds.minX + leading, y: bounds.minY + top), anchor: .topLeading, proposal: ProposedViewSize(size))
        }
    }
}

extension CurveMark.Side {
    /// The leading edge of a word `width` wide on this side of `across`, `gap` from it.
    fileprivate func leading(of width: CGFloat, at across: CGFloat, gap: CGFloat) -> CGFloat {
        switch self {
        case .centered: across - width / 2
        case .leading: across - gap - width
        case .trailing: across + gap
        }
    }
}
