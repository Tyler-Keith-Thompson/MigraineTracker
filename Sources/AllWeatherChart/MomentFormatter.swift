import BarometerService
import Foundation
import MigraineLog
import PressureTimelineModule
import PressureUnits

/// How the history screen writes and says a moment selected on its line charts, in the screen's
/// locale, calendar and time zone and the person's unit.
///
/// The callout over the chart shows the words, and each line's VoiceOver value says them,
/// so what a person reads and hears is the same.
package struct MomentFormatter {
    /// The unit the pressures are written in.
    package let unit: PressureUnit
    /// Every entry logged, or nil while they aren't known, when the words say so instead of "none";
    /// a moment's starts are matched to them to name each one's kind.
    package let entries: [MigraineEntry]?
    package let locale: Locale
    package let calendar: Calendar
    package let timeZone: TimeZone
    /// Whether the barometer readings were taken on this device, rather than synced from the
    /// person's iPhone to one with no barometer, which the words then say.
    package let barometerIsOnThisDevice: Bool
    /// What the words call this device, "iPhone" or "iPad", whose barometer they name when it has
    /// one.
    package let deviceName: String
    /// Which kinds the filter shows, which the words name when none of them started in a moment or
    /// they can't be shown.
    package let filter: PainKindFilter
    /// Whether the log holds a kind other than a migraine, when the callout tells kinds apart and
    /// the words, with every kind shown, name pain in general.
    package let logHoldsOtherKinds: Bool

    /// How a moment is written and said, given each of these.
    package init(
        unit: PressureUnit, entries: [MigraineEntry]?, locale: Locale, calendar: Calendar, timeZone: TimeZone,
        barometerIsOnThisDevice: Bool, deviceName: String, filter: PainKindFilter, logHoldsOtherKinds: Bool
    ) {
        self.unit = unit
        self.entries = entries
        self.locale = locale
        self.calendar = calendar
        self.timeZone = timeZone
        self.barometerIsOnThisDevice = barometerIsOnThisDevice
        self.deviceName = deviceName
        self.filter = filter
        self.logHoldsOtherKinds = logHoldsOtherKinds
    }

    /// The calendar in the screen's time zone, whose days the times fall in.
    private var localCalendar: Calendar {
        var calendar = calendar
        calendar.timeZone = timeZone
        return calendar
    }

    // A span rather than its start alone: a point stands for all of its bucket, which may be a
    // minute or several days, and its length says how precise the callout is.
    /// When `moment` starts and ends: "Dec 15, 2026, 3:00 – 4:00 PM", or the days alone for a
    /// moment of a day or more: "Dec 13 – 14, 2026".
    package func time(of moment: PressureMoment, spoken: Bool = false) -> String {
        time(of: moment.interval, spoken: spoken)
    }

    /// When `interval` starts and ends, written as a moment's span is: "Dec 15, 2026, 3:00 – 4:00 PM".
    package func time(of interval: DateInterval, spoken: Bool = false) -> String {
        let dates: Date.FormatStyle.DateStyle = spoken ? .long : .abbreviated
        guard interval.duration < 86_400 else {
            // The last day the moment covers rather than the day after it ends.
            let lastDay = interval.end.addingTimeInterval(-1)
            let style = Date.IntervalFormatStyle(date: dates, time: .omitted, locale: locale, calendar: calendar, timeZone: timeZone)
            return (interval.start ..< max(interval.start, lastDay)).formatted(style)
        }
        let style = Date.IntervalFormatStyle(date: dates, time: .shortened, locale: locale, calendar: calendar, timeZone: timeZone)
        return (interval.start ..< interval.end).formatted(style)
    }

    // The callout's, narrower than the header's over it, which already says the year.
    /// When `moment` starts and ends, as the callout writes it: "Dec 15, 3:00 – 4:00 PM" without the
    /// year, or the days alone for a moment of a day or more: "Dec 13 – 14, 2026".
    package func compactTime(of moment: PressureMoment) -> String {
        compactTime(of: moment.interval)
    }

    /// When `interval` starts and ends, written as a moment's span is in the callout: "Dec 15, 3:00 –
    /// 4:00 PM".
    package func compactTime(of interval: DateInterval) -> String {
        guard interval.duration < 86_400 else {
            return time(of: interval)
        }
        let day = interval.start.formatted(
            Date.FormatStyle(date: .omitted, time: .omitted, locale: locale, calendar: calendar, timeZone: timeZone).month(.abbreviated).day()
        )
        guard localCalendar.isDate(interval.start, inSameDayAs: interval.end) else {
            // An interval's style would write both dates again, though the hours past midnight say it.
            return "\(day), \(interval.start.formatted(timeOfDay)) – \(interval.end.formatted(timeOfDay))"
        }
        let hours = (interval.start ..< interval.end).formatted(
            Date.IntervalFormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: timeZone)
        )
        return "\(day), \(hours)"
    }

    /// A source's pressure in the moment with its unit, "1013 hPa", the forecast's after the word,
    /// "Forecast: 1013 hPa", or "No reading".
    package func pressure(of reading: PressureMoment.Reading) -> String {
        guard let pressure = reading.pressure?.formatted(pressureStyle) else {
            return "No reading"
        }
        let written = "\(pressure.digits) \(pressure.symbol)"
        return reading.source == .forecast ? "Forecast: \(written)" : written
    }

    /// A source's change over the three hours before the moment: "Change over 3 hours: +1.2 hPa",
    /// or a dash when there aren't the readings to tell.
    package func change(of reading: PressureMoment.Reading) -> String {
        guard let change = reading.threeHourChange?.formatted(changeStyle) else {
            return "Change over 3 hours: —"
        }
        return "Change over 3 hours: \(change.digits) \(change.symbol)"
    }

    /// A source's change over the three hours before the moment as the callout writes it beside the
    /// pressure: "+1.2 hPa in 3 h", or "— in 3 h" when there aren't the readings to tell.
    package func compactChange(of reading: PressureMoment.Reading) -> String {
        guard let change = reading.threeHourChange?.formatted(changeStyle) else {
            return "— in 3 h"
        }
        return "\(change.digits) \(change.symbol) in 3 h"
    }

    /// A weather condition's value in the moment with its unit, "68°F" or "64%", the forecast's after
    /// the word, "Forecast: 52°F", "Forecast: 48, Good", or "No reading".
    package func value(of reading: PressureMoment.ConditionReading) -> String {
        guard let value = reading.value else { return "No reading" }
        let written = reading.condition.written(value, locale: locale)
        return reading.source == .forecast ? "Forecast: \(written)" : written
    }

    /// The entries that started in the moment, by kind: "Migraine started at 3:12 PM", "Joint pain
    /// started at 3:12 PM", "2 migraines started", "2 migraines and 1 headache started"; when none
    /// did, "No migraine started", "No headache started" for the kind picked, or "No pain started"
    /// with every kind shown and another than migraine logged; or that they can't be shown
    /// ("Migraines can't be shown right now.", "Your pain log can't be shown right now.").
    package func migraines(of moment: PressureMoment) -> String {
        guard let entries else {
            return filter.unknown(logHoldsOtherKinds: logHoldsOtherKinds)
        }
        let kinds = moment.migraines.kinds(among: entries)
        if kinds.count == 1, let kind = kinds.first {
            return "\(kind.title) started at \(moment.migraines[0].formatted(timeOfDay))"
        }
        let counted = kinds.counted
        guard !counted.isEmpty else { return filter.noneStarted(logHoldsOtherKinds: logHoldsOtherKinds) }
        let phrases = counted.map { $0.kind.counted($0.count) }
        return "\(phrases.formatted(.list(type: .and).locale(locale))) started"
    }

    /// Whether the log is known to hold nothing the filter shows that started in `moment`.
    package func nothingStarted(in moment: PressureMoment) -> Bool {
        entries.map { moment.migraines.kinds(among: $0).isEmpty } ?? false
    }

    // A line a kind rather than one sentence, so each kind's words stand beside its symbol.
    /// The entries that started in the moment as a line for each kind, in the order each first
    /// started: one entry alone as "Headache started at 3:12 PM", several as "2 migraines started",
    /// "1 headache started"; none when nothing started or the entries aren't known.
    package func startedLines(of moment: PressureMoment) -> [StartedLine] {
        guard let entries else { return [] }
        let kinds = moment.migraines.kinds(among: entries)
        if kinds.count == 1, let kind = kinds.first {
            return [StartedLine(kind: kind, words: "\(kind.title) started at \(moment.migraines[0].formatted(timeOfDay))")]
        }
        return kinds.counted.map { StartedLine(kind: $0.kind, words: "\($0.kind.counted($0.count)) started") }
    }

    /// The callout's line for the entries while no moment is selected: "Migraines: —", "Headaches:
    /// —" for the kind picked, or "Pain logged: —" with every kind shown and another than migraine
    /// logged.
    package var noMomentStarted: String {
        "\(filter.title(logHoldsOtherKinds: logHoldsOtherKinds)): —"
    }

    // In a moment still to come the forecast's pressure and conditions stand in the weather's place,
    // which has none there, said first as the callout shows them, and elsewhere the forecast, which
    // has none either, goes unsaid.
    /// The whole callout as VoiceOver says it: "December 15, 2026, 3:00 – 4:00 PM. Weather
    /// sea-level pressure 1013 hectopascals, change over 3 hours +1.2 hectopascals. Phone barometer
    /// pressure, no reading. Temperature 68 degrees Fahrenheit. Relative humidity 64 percent. US Air
    /// Quality Index 42, good. No migraine started.", or in a moment in the forecast, "… Forecast
    /// sea-level pressure 1009 hectopascals, change over 3 hours -2.1 hectopascals. Phone barometer
    /// pressure, no reading. Forecast temperature 52 degrees Fahrenheit. …"
    package func spoken(_ moment: PressureMoment) -> String {
        let forecast = moment.readings.first { $0.source == .forecast }
        let said = moment.readings.compactMap { reading in
            switch reading.source {
            case .weather: moment.isForecast ? forecast : reading
            case .forecast: nil
            case .barometer: reading
            }
        }
        let readings = said.map { reading in
            let name = reading.source.spokenName(barometerIsOnThisDevice: barometerIsOnThisDevice, deviceName: deviceName)
            guard let pressure = reading.pressure?.formatted(pressureStyle) else {
                return "\(name), no reading."
            }
            guard let change = reading.threeHourChange?.formatted(changeStyle) else {
                return "\(name) \(pressure.spoken), not enough readings for a change over 3 hours."
            }
            return "\(name) \(pressure.spoken), change over 3 hours \(change.spoken)."
        }
        let conditions = moment.conditions.filter { $0.source == .weather }.compactMap { moment.shownReading(of: $0.condition) }.map { reading in
            let name = reading.condition.spokenName(of: reading.source)
            guard let value = reading.value else {
                return "\(name), no reading."
            }
            return "\(name) \(reading.condition.spoken(value, locale: locale))."
        }
        let migraines = migraines(of: moment)
        let ending = migraines.hasSuffix(".") ? migraines : "\(migraines)."
        return ([time(of: moment, spoken: true) + "."] + readings + conditions + [ending]).joined(separator: " ")
    }

    // Without the word "Forecast", which the header over the chart says once for every value.
    /// What the key under all the weather shows of a series at the moment: "29.92 inHg", "68°F", the
    /// forecast's in a moment still to come, or "No reading".
    package func value(of quantity: WeatherSeries.Quantity, at moment: PressureMoment) -> String {
        switch quantity {
        case .pressure:
            guard let pressure = moment.shownPressure?.pressure?.formatted(pressureStyle) else { return "No reading" }
            return "\(pressure.digits) \(pressure.symbol)"
        case .temperature, .humidity, .airQuality:
            guard let reading = moment.shownReading(of: quantity), let value = reading.value else { return "No reading" }
            return reading.condition.written(value, locale: locale)
        }
    }

    /// What the key under all the weather shows of the barometer at the moment: "29.12 inHg", what it read
    /// there, or "No reading".
    package func barometerValue(at moment: PressureMoment) -> String {
        moment.readings.first { $0.source == .barometer }.map(pressure(of:)) ?? "No reading"
    }

    /// What a key of symbols shows of a series at the moment: "29.92", "68°F", "64%", "AQI 42", or nil for
    /// no reading.
    func compactValue(of quantity: WeatherSeries.Quantity, at moment: PressureMoment) -> String? {
        guard quantity != .pressure else { return moment.shownPressure?.pressure?.formatted(pressureStyle).digits }
        guard let reading = moment.shownReading(of: quantity), let value = reading.value else { return nil }
        return quantity == .airQuality
            ? "AQI \(reading.condition.digits(value, locale: locale))"
            : reading.condition.written(value, locale: locale)
    }

    /// What a key of symbols shows of the barometer at the moment: "29.12", or nil for no reading.
    func compactBarometerValue(at moment: PressureMoment) -> String? {
        moment.readings.first { $0.source == .barometer }?.pressure?.formatted(pressureStyle).digits
    }

    /// The barometer as VoiceOver names it: "Phone barometer pressure".
    package var spokenBarometer: String {
        PressureSource.barometer.spokenName(barometerIsOnThisDevice: barometerIsOnThisDevice, deviceName: deviceName)
    }

    /// The barometer's reading at the moment in a sentence: "Phone barometer pressure 29.12 inches of
    /// mercury."
    package func spokenBarometer(at moment: PressureMoment) -> String {
        let reading = moment.readings.first { $0.source == .barometer }?.pressure
        return reading.map { "\(spokenBarometer) \($0.formatted(pressureStyle).spoken)." } ?? "\(spokenBarometer), no reading."
    }

    /// The moment as VoiceOver says it on the chart of all the weather: when it was, each line's value,
    /// the barometer's after the pressure's when `showsBarometer`, those of `health`, and what started
    /// in it: "December 15, 2026, 3:00 – 4:00 PM. Weather sea-level pressure 29.92 inches of mercury.
    /// Temperature 68 degrees Fahrenheit. Relative humidity 64 percent. US Air Quality Index 42, good.
    /// Sleep 7 hours 12 minutes, night to December 15. No migraine started."
    package func spokenWeather(_ moment: PressureMoment, showsBarometer: Bool, health: [HealthSeries]) -> String {
        let lines = WeatherSeries.Quantity.allCases.flatMap { quantity in
            [spoken(quantity, at: moment)] + (quantity == .pressure && showsBarometer ? [spokenBarometer(at: moment)] : [])
        }
        return spoken(moment, saying: lines + health.map { spoken($0, at: moment) })
    }

    /// The moment in words: when it was, `sentences`, and what started in it.
    private func spoken(_ moment: PressureMoment, saying sentences: [String]) -> String {
        let started = migraines(of: moment)
        let ending = started.hasSuffix(".") ? started : "\(started)."
        return ([time(of: moment, spoken: true) + "."] + sentences + [ending]).joined(separator: " ")
    }

    /// A line's value at the moment in a sentence: "Forecast temperature 52 degrees Fahrenheit.",
    /// "Relative humidity, no reading."
    package func spoken(_ quantity: WeatherSeries.Quantity, at moment: PressureMoment) -> String {
        switch quantity {
        case .pressure:
            let source: PressureSource = moment.isForecast ? .forecast : .weather
            let name = source.spokenName(barometerIsOnThisDevice: barometerIsOnThisDevice, deviceName: deviceName)
            return moment.shownPressure?.pressure.map { "\(name) \($0.formatted(pressureStyle).spoken)." } ?? "\(name), no reading."
        case .temperature, .humidity, .airQuality:
            guard let reading = moment.shownReading(of: quantity) else { return "\(quantity.title), no reading." }
            let name = reading.condition.spokenName(of: reading.source)
            return reading.value.map { "\(name) \(reading.condition.spoken($0, locale: locale))." } ?? "\(name), no reading."
        }
    }

    private var pressureStyle: PressureFormatStyle {
        .pressure(in: unit).locale(locale)
    }

    private var changeStyle: PressureChangeFormatStyle {
        .pressureChange(in: unit).locale(locale)
    }

    private var timeOfDay: Date.FormatStyle {
        Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: timeZone)
    }
}

extension PressureSource {
    // The panels' names, written again here rather than shared, since each view's words are its own
    // to change. A moment in the forecast shows its pressure in the weather's row, under the
    // weather's title, so the callout never titles a row the forecast's.
    // An iPhone's barometer keeps "phone", as people say it. Another device with a barometer, an
    // iPad, charts its own readings and the iPhone's synced ones, the iPhone's standing in a minute
    // both read, so the title names both rather than claim the line is the iPad's alone; on an
    // iPhone an iPad's minutes are the exception, read only while the iPhone read none.
    /// The source as the callout titles it: "Weather, sea level", "Your phone's barometer" (on an
    /// iPad, "Barometer, from your iPad and iPhone"), or on a device with no barometer of its own, "Barometer, from
    /// your iPhone".
    package func calloutTitle(barometerIsOnThisDevice: Bool, deviceName: String) -> String {
        switch self {
        case .weather: "Weather, sea level"
        case .barometer where !barometerIsOnThisDevice: "Barometer, from your iPhone"
        case .barometer where deviceName == "iPhone": "Your phone's barometer"
        case .barometer: "Barometer, from your \(deviceName) and iPhone"
        case .forecast: "Forecast, sea level"
        }
    }

    /// The source as VoiceOver names it: "Weather sea-level pressure", "Phone barometer pressure"
    /// (on an iPad, "Barometer pressure from your iPad and iPhone"), or "Barometer pressure from your iPhone".
    fileprivate func spokenName(barometerIsOnThisDevice: Bool, deviceName: String) -> String {
        switch self {
        case .weather: "Weather sea-level pressure"
        case .barometer where !barometerIsOnThisDevice: "Barometer pressure from your iPhone"
        case .barometer where deviceName == "iPhone": "Phone barometer pressure"
        case .barometer: "Barometer pressure from your \(deviceName) and iPhone"
        case .forecast: "Forecast sea-level pressure"
        }
    }
}

extension MomentFormatter {
    /// The entries of one kind that started in a moment, in words.
    package struct StartedLine: Hashable {
        /// The kind that started.
        package let kind: PainKind
        /// "2 migraines started", or "Headache started at 3:12 PM" for an entry alone.
        package let words: String
    }
}

extension [PainKind] {
    /// Each kind with how many times it appears, in the order each first appears.
    fileprivate var counted: [(kind: PainKind, count: Int)] {
        reduce(into: []) { counts, kind in
            if let index = counts.firstIndex(where: { $0.kind == kind }) {
                counts[index].count += 1
            } else {
                counts.append((kind, 1))
            }
        }
    }
}

extension [Date] {
    // By start, each entry used once, so two entries that started at the same moment each give their
    // own kind; a start no entry has, which the list and the charts can't disagree on, counts as a
    // migraine.
    /// The kind of the entry that started at each of these moments, in their order.
    fileprivate func kinds(among entries: [MigraineEntry]) -> [PainKind] {
        var unused = entries
        return map { start in
            guard let index = unused.firstIndex(where: { $0.start == start }) else { return .migraine }
            return unused.remove(at: index).kind
        }
    }
}
