import Foundation

// One line a part of the weather rather than one a span: four spans of three quantities made a card
// of a dozen sentences before it alone, most of them saying the same change again over a longer
// span. The span kept is the one least like the person's ordinary days at that hour, as that is what
// the card is for; a tie goes to the larger change, the one a person would have felt. A change with
// no rate (fewer than a week of ordinary days answered) can't be called ordinary, so the largest of
// those stands when none of its spans has a rate.
extension EpisodeWeather {
    /// What the card says about the 24 hours before the episode: for each part of the weather whose
    /// change over some span was rare at the episode's hour, that span's change, the rarest (the
    /// larger change on a tie); the parts that changed only as on ordinary days; and those that held
    /// steady over every span.
    public var beforeSide: WeatherSide<ChangeBefore> {
        var unusual: [ChangeBefore] = []
        var ordinary: [WeatherQuantity] = []
        var steady: [WeatherQuantity] = []
        for quantity in WeatherQuantity.allCases {
            let changes = before.filter { $0.quantity == quantity }
            guard !changes.isEmpty else { continue }
            let moved = changes.filter { !$0.isSteady }
            if moved.isEmpty {
                steady.append(quantity)
            } else if let line = Self.unusual(moved, rate: \.rate, size: \.change) {
                unusual.append(line)
            } else {
                ordinary.append(quantity)
            }
        }
        return WeatherSide(unusual: unusual, ordinary: ordinary, steady: steady)
    }

    /// What the card says about the 8 hours after the logged hour: for each part of the weather, the
    /// rarest of its events that came (the larger on a tie) when it was rare at that hour, then all
    /// three together whenever that came; and the parts whose events came only as on ordinary days.
    /// A part none of whose events came isn't named.
    public var afterSide: WeatherSide<EventOccurrence> {
        var unusual: [EventOccurrence] = []
        var ordinary: [WeatherQuantity] = []
        for quantity in WeatherQuantity.allCases {
            let occurrences = after.filter { $0.event.quantity == quantity }
            guard !occurrences.isEmpty else { continue }
            if let line = Self.unusual(occurrences, rate: \.rate, size: { $0.size ?? 0 }) {
                unusual.append(line)
            } else {
                ordinary.append(quantity)
            }
        }
        unusual += after.filter { $0.event.quantity == nil }
        return WeatherSide(unusual: unusual, ordinary: ordinary, steady: [])
    }

    /// The line of `candidates` to show: the rarest, the larger on a tie, when it is rare; the
    /// largest when none has a rate; else `nil`, as they came as on ordinary days.
    private static func unusual<Line>(_ candidates: [Line], rate: (Line) -> BaseRate?, size: (Line) -> Double) -> Line? {
        let rated = candidates.filter { rate($0) != nil }
        guard !rated.isEmpty else {
            return candidates.max { abs(size($0)) < abs(size($1)) }
        }
        let rarest = rated.min { first, second in
            let firstProportion = rate(first)?.proportion ?? 1
            let secondProportion = rate(second)?.proportion ?? 1
            guard firstProportion == secondProportion else { return firstProportion < secondProportion }
            return abs(size(first)) > abs(size(second))
        }
        guard let rarest, let proportion = rate(rarest)?.proportion, proportion < OrdinaryHours.rareRate else { return nil }
        return rarest
    }
}
