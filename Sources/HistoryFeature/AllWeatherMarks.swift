import DesignSystem
import MigraineLog
import PressureTimelineModule
import SwiftUI

// Drawn once behind the bands rather than by each band's chart, so a mark, the shade and the moment
// read as one line or one span through all of them, between the bands too, and can't stand at
// a different x in one. The lines stop at each band's words, which one through them would make hard to
// read.
/// What runs through every band of all the weather, top to bottom: the forecast's shade, labelled
/// "Forecast" up to the extra large text size, a dashed line at the start of each entry marked, in its
/// kind's color, with its symbol over it once the marks tell kinds apart, and a solid line at the
/// moment selected.
struct AllWeatherMarks: View {
    /// The frame that holds every band's plot.
    let plots: CGRect
    /// The frame of each band's words, which the lines leave clear.
    let words: [CGRect]
    /// The times the plots span.
    let domain: ClosedRange<Date>
    /// When the forecast's shade starts, or nil while no band has a forecast.
    let forecastStart: Date?
    /// The entries marked.
    let marks: PainMarks
    /// The moment selected, or nil while none is.
    let selected: PressureMoment?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledSpacing(.withinItem) private var symbolSpacing

    /// How wide and tall a mark's symbol is, as on the other charts: fixed, since it stands for its
    /// kind, which the key names in text that grows.
    static let symbolSize: CGFloat = 10

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let start = forecastStart.map(x(of:)) {
                shade(from: start)
            }
            lines
                .mask {
                    AllButFrames(frames: words)
                        .fill(style: FillStyle(eoFill: true))
                }
            if marks.distinguishesKinds {
                ForEach(marks.uniqueMarked, id: \.id) { entry in
                    let style = PainMarkStyle(entry.kind.category)
                    style.symbol
                        .fill(style.color)
                        .frame(width: Self.symbolSize, height: Self.symbolSize)
                        .offset(x: x(of: entry.start) - Self.symbolSize / 2, y: -Self.symbolSize - symbolSpacing)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// The entries' lines, then the moment's over them.
    private var lines: some View {
        ZStack(alignment: .topLeading) {
            ForEach(marks.uniqueMarked, id: \.id) { entry in
                UprightLine(position: x(of: entry.start), top: top, bottom: plots.maxY)
                    .stroke(PainMarkStyle(entry.kind.category).color, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
            }
            if let ruleTime {
                UprightLine(position: x(of: ruleTime), top: plots.minY, bottom: plots.maxY)
                    .stroke(Color.ink, lineWidth: 3)
            }
        }
    }

    // The first moment can start before the plots do, as over the whole history, which starts at the
    // first entry rather than at its hour; VoiceOver can step past a chart that ends at now.
    /// Where the moment's line stands: its start, or the plots' start when that is later; nil while
    /// none is selected or it starts past the plots' end.
    var ruleTime: Date? {
        guard let start = selected?.interval.start, start <= domain.upperBound else { return nil }
        return max(start, domain.lowerBound)
    }

    // From over the first label once there are symbols, which would otherwise stand on its words.
    /// Where the marks start.
    private var top: CGFloat {
        marks.distinguishesKinds ? 0 : plots.minY
    }

    // Its word in the row over the first plot, at the far end from the label, rather than on the plot,
    // where the line runs through it.
    /// The forecast's span, from `start` to the plots' trailing edge.
    private func shade(from start: CGFloat) -> some View {
        Rectangle()
            .fill(Color.chartForecastSpan)
            .overlay(alignment: .topTrailing) {
                // Not at the largest sizes, where the word would run into the first band's value; the
                // caption over the bands says it there. Nor in one of the forecast's moments, whose
                // values say it.
                if dynamicTypeSize <= .xLarge, selected?.isForecast != true {
                    Text("Forecast")
                        .font(.footnoteRegular)
                        .foregroundStyle(Color.inkMuted)
                        .padding(.withinItem)
                }
            }
            .frame(width: max(plots.maxX - start, 0), height: plots.maxY)
            .offset(x: start)
    }

    /// Where `date` stands across the plots.
    private func x(of date: Date) -> CGFloat {
        let length = domain.upperBound.timeIntervalSince(domain.lowerBound)
        guard length > 0 else { return plots.minX }
        return plots.minX + plots.width * date.timeIntervalSince(domain.lowerBound) / length
    }
}

/// An upright line at one x, from one y to another.
private struct UprightLine: Shape {
    let position: CGFloat
    let top: CGFloat
    let bottom: CGFloat

    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX + position, y: rect.minY + top))
            path.addLine(to: CGPoint(x: rect.minX + position, y: rect.minY + bottom))
        }
    }
}

/// The whole rectangle and each of the frames, so an even-odd fill leaves the frames out.
private struct AllButFrames: Shape {
    let frames: [CGRect]

    func path(in rect: CGRect) -> Path {
        Path { path in
            path.addRect(rect)
            path.addRects(frames)
        }
    }
}
