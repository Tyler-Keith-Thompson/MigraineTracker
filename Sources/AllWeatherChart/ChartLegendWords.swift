import BarometerService
import PressureTimelineModule

/// What the legend of a history chart says: short lines on each thing the chart draws that needs explaining,
/// and nothing of what it doesn't draw.
package struct ChartLegendWords: Equatable {
    /// What is said of the lines, in order.
    let rows: [Row]
    /// What is said of the person's sleep and heart rate variability, after the lines, or nil while the
    /// chart draws neither.
    let health: HealthLegendWords?

    /// The words, or nil when there is nothing to explain.
    private init?(rows: [Row], health: HealthLegendWords? = nil) {
        guard !rows.isEmpty || health != nil else { return nil }
        self.rows = rows
        self.health = health
    }

    // The runs as they are drawn, averaged by the day or the week over a long period, whose gaps may be fewer
    // than the readings'. A forecast that starts after its line stops isn't a break in the line.
    /// The words for what the chart of all the weather draws, or nil while it holds only unbroken lines of
    /// the weather's.
    package init?(_ plot: OverlaidPlot, logHoldsOtherKinds: Bool) {
        let broken = plot.weather.first { $0.segments.count > 1 }
        let barometer = plot.barometer.map { series in
            [Row.barometerBesidePressure] + (series.segments.count > 1 ? [.overlaidBarometerGap] : [])
        }
        self.init(
            rows: (broken.map { [.weatherGap(.broken(.weather($0.quantity)))] } ?? []) + (barometer ?? []),
            health: HealthLegendWords(plot, logHoldsOtherKinds: logHoldsOtherKinds)
        )
    }

    /// The words for a chart of `timeline` alone: of the barometer's, why it reads as it does, and of
    /// either's, its breaks; nil for an unbroken line of the weather's, or no line.
    package init?(_ timeline: PressureTimeline) {
        let isBroken = timeline.segments.count > 1
        switch timeline.source {
        case .barometer where !timeline.segments.isEmpty: self.init(rows: [.height] + (isBroken ? [.barometerGap] : []))
        case .weather, .barometer, .forecast: self.init(rows: isBroken ? [.weatherGap(.single)] : [])
        }
    }

    /// The words for a chart of `timeline` alone: its breaks, or nil while it has none.
    package init?(_ timeline: ConditionTimeline) {
        self.init(rows: timeline.segments.count > 1 ? [.weatherGap(.single)] : [])
    }
}

extension ChartLegendWords {
    /// A drawing and the lines on it.
    struct Row: Hashable {
        let drawing: Drawing
        let lines: [String]
    }

    /// What is drawn beside a row's lines.
    enum Drawing: Hashable {
        /// A piece of the chart's lines.
        case line(LineSample.Line)
        /// A height.
        case height
    }
}

extension ChartLegendWords.Row {
    fileprivate static func weatherGap(_ line: LineSample.Line) -> Self {
        Self(drawing: .line(line), lines: ["Gap: nothing was recorded then."])
    }

    // PressureTimeline and BarometerDepartures end a run of the barometer's points for these three.
    private static let barometerGapReasons = "no readings, another device or place."

    fileprivate static let barometerGap = Self(drawing: .line(.single), lines: ["Gap: \(barometerGapReasons)"])

    // Named, as the weather's gap, for another reason, may be explained above it.
    fileprivate static let overlaidBarometerGap = Self(
        drawing: .line(.broken(.barometer)), lines: ["Barometer gap: \(barometerGapReasons)"]
    )

    fileprivate static let barometerBesidePressure = Self(
        drawing: .line(.barometerBesidePressure),
        lines: [
            "Barometer: shown as it moved unlike the weather.",
            "Lined up with pressure. Real reading: in the key."
        ]
    )

    // "It" rather than "you", as an iPad's chart holds the iPhone's readings too.
    fileprivate static let height = Self(
        drawing: .height,
        lines: ["Barometer: pressure where it is, lower higher up.", "The weather's pressure is corrected to sea level."]
    )
}
