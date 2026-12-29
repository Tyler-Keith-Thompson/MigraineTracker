import Foundation

// The barometer's place on the pressure's scale.
extension OverlaidPlot {
    // Twenty hectopascals is a week's weather, so a barometer that departs by less than that shows whole
    // over a calm day; a flight's 200 would press the pressure's own line flat for the sake of a dive that
    // reads as one from its first hundredth.
    /// The widest span of pressure, in hectopascals, the scale opens to for the barometer, unless twice
    /// the pressure's own is wider.
    static let widestScale = 20.0

    /// The values at the foot and the top of the pressure's span: its lowest and highest, and past them the
    /// barometer's, as far as keeps the pressure line to half the span or the scale to ``widestScale``
    /// (`widest`, in the values' unit), whichever leaves more room.
    static func scale(of pressure: ClosedRange<Double>, holding barometer: ClosedRange<Double>, widest: Double) -> ClosedRange<Double> {
        let length = pressure.upperBound - pressure.lowerBound
        let under = max(pressure.lowerBound - barometer.lowerBound, 0)
        let over = max(barometer.upperBound - pressure.upperBound, 0)
        guard under + over > 0 else { return pressure }
        let share = min(max(2 * length, widest) - length, under + over) / (under + over)
        return pressure.lowerBound - under * share ... pressure.upperBound + over * share
    }

    /// How high the lowest and the highest value written of `series` stand: the ends of its span, but for
    /// the pressure's and the barometer's while they share a scale, and for the Health data, whose scale
    /// holds what is usual too.
    func figureHeights(of series: OverlaidSeries) -> ClosedRange<Double> {
        let span = span(of: series)
        let written = switch series {
        case .barometer: barometer?.extremes
        case .weather(.pressure): barometer == nil ? nil : extremes(of: series)
        case .weather: nil as ClosedRange<Double>?
        // One value alone, with no usual, stands halfway up, where two figures would meet.
        case .health: scale(of: series).flatMap { $0.lowerBound < $0.upperBound ? extremes(of: series) : nil }
        }
        guard let ends = written else { return span }
        func held(_ value: Double) -> Double {
            min(max(height(of: value, in: series), span.lowerBound), span.upperBound)
        }
        return held(ends.lowerBound) ... held(ends.upperBound)
    }
}

extension [TimelineChart.Point] {
    // Cut at the edge rather than at the last point inside, so a line that goes off the scale is seen to
    // run off it.
    /// The runs of the line through these points, oldest first, that stand within `bounds`, each begun and
    /// ended where the line crosses them.
    func cut(to bounds: ClosedRange<Double>) -> [[TimelineChart.Point]] {
        var runs: [[TimelineChart.Point]] = []
        var isInside = false
        for (index, point) in enumerated() {
            let holds = bounds.contains(point.value)
            if index > 0, holds != isInside {
                let earlier = self[index - 1]
                let (inside, outside) = holds ? (point, earlier) : (earlier, point)
                let edge = outside.value > bounds.upperBound ? bounds.upperBound : bounds.lowerBound
                let share = (edge - inside.value) / (outside.value - inside.value)
                let crossing = TimelineChart.Point(
                    time: inside.time + share * outside.time.timeIntervalSince(inside.time), value: edge
                )
                if holds {
                    runs.append([crossing])
                } else {
                    runs[runs.count - 1].append(crossing)
                }
            } else if index == 0, holds {
                runs.append([])
            }
            if holds { runs[runs.count - 1].append(point) }
            isInside = holds
        }
        return runs
    }
}
