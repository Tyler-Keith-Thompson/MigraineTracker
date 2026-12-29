import PressureTimelineModule

// The key of a chart with no room for names, as Home's: each value as short as it can be told apart by
// its symbol, the pressure without its unit, which the figure over the chart has.
extension AllWeatherWords {
    /// One series in a key of symbols and values.
    package struct CompactEntry: Equatable {
        /// The series the symbol stands for.
        package let series: OverlaidSeries
        /// Its value, the newest or the one at the moment selected: "29.92", "52°F", "64%", "AQI 42",
        /// "7h 12m", or a dash for none.
        package let value: String
        /// Whether the value is of the newest hour, or of the moment selected; false for an older one and
        /// for none.
        package let isCurrent: Bool
        /// The value as VoiceOver says it, whole.
        package let spoken: String
        /// Whether the plot draws the series, so it can be brought forward.
        package let isDrawn: Bool
    }

    /// The key's ``entries`` as symbols and short values, in the same order.
    package var compactEntries: [CompactEntry] {
        entries.map { entry in
            let value = compactValue(of: entry.series)
            // A night's date is always beside its value in the full key, and is no sign of its age.
            let isDated = if case .health = entry.series { false } else { entry.time != nil }
            return CompactEntry(
                series: entry.series, value: value ?? "—", isCurrent: value != nil && !isDated, spoken: entry.spoken, isDrawn: entry.isDrawn
            )
        }
    }

    private func compactValue(of series: OverlaidSeries) -> String? {
        switch series {
        case .weather(let quantity):
            if let selected { return formatter.compactValue(of: quantity, at: selected) }
            guard let line = drawing.weather.first(where: { $0.quantity == quantity }), let last = line.segments.last?.last else { return nil }
            return line.compact(last.value)
        case .barometer:
            if let selected { return formatter.compactBarometerValue(at: selected) }
            return drawing.plot.barometer?.latestDigits
        case .health(let quantity):
            guard let health = drawing.plot.health.first(where: { $0.quantity == quantity }) else { return nil }
            let mark = selected.map { health.mark(at: $0.interval.start) } ?? health.marks.last
            return mark.map { quantity.compact($0.value, locale: formatter.locale) }
        }
    }
}

extension WeatherSeries {
    /// `value` as the key of symbols writes it.
    fileprivate func compact(_ value: Double) -> String {
        switch quantity {
        case .pressure: digits(value)
        case .temperature, .humidity: written(value)
        case .airQuality: "AQI \(digits(value))"
        }
    }
}
