import HealthTimelineModule

/// What the legend of the chart of all the weather says of the person's sleep and heart rate variability:
/// short lines on what each mark is, for the kinds the plot draws alone.
///
/// "Usual" is always the person's own; no line says what is normal, or what to make of a value.
package struct HealthLegendWords: Equatable {
    /// The kinds explained, in the order the key names them; one at least.
    let quantities: [HealthSeries.Quantity]
    /// Whether a mark is a night or a day, or a week's average.
    let grain: HealthTimeline.Grain
    /// Whether the plot draws a line of what is usual.
    let holdsUsual: Bool
    /// Whether the log holds a kind of pain other than a migraine.
    let logHoldsOtherKinds: Bool

    /// The words for what `plot` draws, or nil while it draws neither sleep nor heart rate variability.
    package init?(_ plot: OverlaidPlot, logHoldsOtherKinds: Bool) {
        guard let first = plot.health.first else { return nil }
        self.init(
            quantities: plot.health.map(\.quantity), grain: first.timeline.grain,
            holdsUsual: plot.health.contains(where: \.holdsUsual), logHoldsOtherKinds: logHoldsOtherKinds
        )
    }

    init(quantities: [HealthSeries.Quantity], grain: HealthTimeline.Grain, holdsUsual: Bool, logHoldsOtherKinds: Bool) {
        self.quantities = quantities
        self.grain = grain
        self.holdsUsual = holdsUsual
        self.logHoldsOtherKinds = logHoldsOtherKinds
    }

    /// The button that opens the legend, as VoiceOver says it: "How to read sleep and heart rate variability".
    package var buttonLabel: String {
        "How to read \(quantities.map { $0.title.lowercased() }.joined(separator: " and "))"
    }

    /// What the marks of `quantity` are.
    func marks(of quantity: HealthSeries.Quantity) -> [String] {
        switch (quantity, grain) {
        case (.sleep, .day): [
            "Sleep: a bar a night, as tall as the hours asleep.",
            "Left edge asleep, right awake. No bar: no data."
        ]
        case (.sleep, .week): [
            "Sleep: a bar a week, the average night's hours.",
            "Edges: the week's start and end. No bar: no data."
        ]
        case (.heartRateVariability, .day): [
            Self.heartRateVariability,
            "Line: one day's average. No line: no data."
        ]
        case (.heartRateVariability, .week): [
            Self.heartRateVariability,
            "Line: one week's average. No line: no data."
        ]
        }
    }

    private static let heartRateVariability =
        "Heart rate variability: how much the time between heartbeats varies, in milliseconds (ms)."

    // HealthTimeline.usualDays and wellBelowUsualShare in words, which its tests hold them to.
    /// What the thin line and the marks that stand out are; empty with too few days for a usual value.
    var usual: [String] {
        holdsUsual ? ["Thin line: your usual, from the 30 days before.", "Stronger color: at least a fifth below it."] : []
    }

    /// What touching the plot does.
    var touch: String {
        switch (grain, quantities) {
        case (.week, _): "Touch the graph for that week's average."
        case (.day, [.sleep]): "Touch the graph for that night's value."
        case (.day, [.heartRateVariability]): "Touch the graph for that day's value."
        case (.day, _): "Touch the graph for that night's or day's value."
        }
    }

    // What the person can do with them, and no claim that either brings pain on.
    /// Why Health data stands on a chart of the weather.
    var reason: String {
        "Here to compare with weather and \(logHoldsOtherKinds ? "pain" : "migraines")."
    }
}
