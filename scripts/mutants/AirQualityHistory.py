# Planted bugs for AirQualityHistory; run with `just mutate AirQualityHistory`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/AirQualityHistory/<file>
# (or `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression.
# Every mutant must be caught; one that survives needs a test, or a note here saying why it is
# equivalent to the original.
#
# Known equivalent mutants (they survive by design): none.
#
# Not planted: passing a CancellationError through the error translation. Afluent's mapError hands
# one on without calling the translation, so the service has no such check to plant a bug in.
#
# Not planted: the forecast's errors passed on untranslated (`AirQualityHistoryError.translating` as
# `{ $0 }`). A closure in the schema's ternary beside the @Sendable function doesn't type-check (the
# compiler fails to produce a diagnostic). The forecast's tests of every failure, each expecting an
# AirQualityHistoryError, would catch it.
#
# Not planted: the transport's URLSession settings (Container.airQualityHistoryTransport). Only the
# live test reaches a real URLSession, and `just mutate` never runs it.
#
# AirQualityHistory.pins.json beside this file names the tests that caught each mutant; `just mutate`
# writes it, and it is committed.

TESTS = ["AirQualityHistoryTests"]

S = "AirQualityHistoryService.swift"
H = "HourlyAirQuality.swift"
Q = "AirQualityForecastService.swift"
R = "PressureReading+AirQuality.swift"

MUTANTS = [
    Mutant("notcoarse", S, "location.coarse", "location"),
    Mutant("latitudeunrounded", S, "(latitude * 100).rounded() / 100", "latitude"),
    Mutant("longitudeunrounded", S, "(longitude * 100).rounded() / 100", "longitude"),
    Mutant("localtimezone", S, 'URLQueryItem(name: "timezone", value: "GMT")', 'URLQueryItem(name: "timezone", value: "auto")'),
    Mutant("shortintervalendsbeforestart", S, "max(interval.start, interval.end.addingTimeInterval(-3_600))", "interval.end.addingTimeInterval(-3_600)"),
    # The mutant before this one writes a second `interval.end.addingTimeInterval(-3_600)` ahead of
    # the original.
    Mutant("enddayfromend", S, "interval.end.addingTimeInterval(-3_600)", "interval.end", nth=1),
    Mutant("startdayasend", S, "interval.start.formatted(Self.day)", "lastHour.formatted(Self.day)"),
    Mutant("rejectedasunavailable", S, "AirQualityHistoryError.rejected", "AirQualityHistoryError.unavailable"),
    # The 429 case's `AirQualityHistoryError.unavailable` comes first, then the one the mutant
    # before this writes, then the 5xx case's.
    Mutant("unavailableasrejected", S, "AirQualityHistoryError.unavailable", "AirQualityHistoryError.rejected", nth=2),
    Mutant("ownerrortranslated", S, "error is AirQualityHistoryError", "false"),
    Mutant("toomanyrequestsrejected", S, "refusal == .tooManyRequests", "false"),
    Mutant("decodingfailuretranslated", S, "error is ContentDecodingError", "false"),
    Mutant("acceptlanguagekept", S, 'request.headerFields.setValue(try AcceptLanguage("en"))', "", mode="stmt"),
    Mutant("pollendropped", H, "CodingKeys.allCases.filter { $0 != .time }", 'CodingKeys.allCases.filter { $0.rawValue != "time" && !$0.rawValue.hasSuffix("_pollen") }'),
    Mutant("timerequested", H, "$0 != .time", "true"),
    Mutant("unitsunchecked", H, "hourly.isIn(hourlyUnits)", "true"),
    Mutant("alignmentunchecked", H, "hourly.isAligned", "true"),
    Mutant(
        "absentunitaccepted",
        H,
        "units.unit(of: key).map { AirQualityUnits.expected[key, default: []].contains($0) } ?? false",
        "units.unit(of: key).map { AirQualityUnits.expected[key, default: []].contains($0) } ?? true",
    ),
    Mutant("absentseriesrequired", H, "series.compactMapValues { $0 }", "series.mapValues { $0 ?? [] }"),
    Mutant("alignedwithfirst", H, "$0.count == time.count", "$0.count == (pm25?.count ?? time.count)"),
    Mutant("microsignrefused", H, '"\\u{00B5}g/m³"', '"ug/m³"'),
    Mutant("greekmurefused", H, '"\\u{03BC}g/m³"', '"mcg/m³"'),
    Mutant("indexunitrefused", H, '["USAQI"]', '["U.S. AQI"]'),
    Mutant("grainsrefused", H, '["grains/m³"]', '["grains/m^3"]'),
    # The ragweed's `grains` in the dictionary of expected units, after the doc comments' and the
    # other pollens'.
    Mutant("ragweedasmicrograms", H, "grains", "micrograms", nth=12),
    # Each value lost first, then the swaps, so each mutant's text is still there, once, when it is
    # planted.
    Mutant("pm10lost", H, "pm10?[index]", "nil"),
    Mutant("ozonelost", H, "ozone?[index]", "nil"),
    Mutant("ragweedlost", H, "ragweedPollen?[index]", "nil"),
    Mutant("pm25aspm10", H, "pm25?[index]", "pm10?[index]"),
    Mutant("nitrogendioxideasozone", H, "nitrogenDioxide?[index]", "ozone?[index]"),
    Mutant("indexaspm25", H, "usAirQualityIndex?[index]", "pm25?[index]"),
    Mutant("birchasalder", H, "birchPollen?[index]", "alderPollen?[index]"),
    Mutant("grassasbirch", H, "grassPollen?[index]", "birchPollen?[index]"),
    Mutant("beforeintervalkept", H, "timestamp >= interval.start", "true"),
    Mutant("intervalendkept", H, "timestamp < interval.end", "timestamp <= interval.end"),
    Mutant("repeatedhouraccepted", H, "seen.insert(timestamp).inserted", "true"),
    Mutant("hourunparsed", H, 'Date("\\(text):00Z", strategy: .iso8601)', 'Date("2026-01-01T00:00:00Z", strategy: .iso8601)'),
    Mutant("airquality", S, '#URL("https://air-quality-api.open-meteo.com/v1/air-quality")', '#URL("https://api.open-meteo.com/v1/forecast")'),
    # The forecast (MT-100).
    Mutant("forecastnotcoarse", Q, "location.coarse", "location"),
    Mutant("forecastlatitudethreeplaces", Q, '"%.2f"', '"%.3f"', nth=0),
    Mutant("forecastvariables", Q, "AirQualitySeries.requestedVariables", '"us_aqi"'),
    Mutant("forecastlocaltimezone", Q, '"GMT"', '"auto"'),
    Mutant("forecastsevendays", Q, '"5"', '"7"'),
    Mutant("forecastendpoint", Q, "_AirQualityHistoryService.endpoint", "_AirQualityHistoryService.endpoint.deletingLastPathComponent()"),
    Mutant("forecastlanguagekept", Q, "$0.namingEnglish()", "$0"),
    Mutant("forecastfromnow", Q, "now.startOfHour", "now"),
    Mutant("forecasthourroundedup", Q, "(timeIntervalSince1970 / 3_600).rounded(.down)", "(timeIntervalSince1970 / 3_600).rounded(.up)"),
    # The forecast's readings carrying the air.
    Mutant("carryingothersources", R, "reading.source == .forecast", "true"),
    Mutant("carryinglastofhour", R, "byHour[reading.timestamp.gmtHour] == nil", "true"),
    Mutant("carryinghourrounded", R, "(timeIntervalSince1970 / 3_600).rounded(.down)", "(timeIntervalSince1970 / 3_600).rounded()"),
    Mutant("carryingplacelost", R, "reading.location", "nil"),
    Mutant("carryingconditionslost", R, "reading.conditions", "nil"),
    Mutant("carryingelevationlost", R, "reading.elevation", "nil"),
    Mutant("carryingretrievallost", R, "reading.retrievedAt", "nil"),
]
