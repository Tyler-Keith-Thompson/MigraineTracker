# Planted bugs for WeatherHistory; run with `just mutate WeatherHistory`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/WeatherHistory/<file>
# (or `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression.
# Every mutant must be caught; one that survives needs a test, or a note here saying why it is
# equivalent to the original.
#
# Known equivalent mutants (they survive by design): none.
#
# Not planted: passing a CancellationError through the error translation. Afluent's mapError hands
# one on without calling the translation, so the service has no such check to plant a bug in.
#
# Not planted: a reading's location (`location: location` is an argument label, not an expression).
# HistoryBackfillTests' first fill test pins it.
#
# Not planted: the transport's URLSession settings (Container.weatherHistoryTransport). Only the
# live test reaches a real URLSession, and `just mutate` never runs it.
#
# WeatherHistory.pins.json beside this file names the tests that caught each mutant; `just mutate`
# writes it, and it is committed.

TESTS = ["WeatherHistoryTests"]

G = "WeatherGaps.swift"
P = "BackfillPlan.swift"
S = "WeatherHistoryService.swift"
H = "HourlyPressure.swift"
E = "WeatherHistoryEndpoint.swift"

MUTANTS = [
    Mutant("heldignored", G, "!heldHours.contains(hour)", "true"),
    Mutant("lasthourdropped", G, "hour <= lastHour", "hour < lastHour"),
    Mutant("firsthourfloored", G, "window.start.hourAtOrAfter", "window.start.hour"),
    Mutant("hourrounded", G, "Int((timeIntervalSince1970 / 3_600).rounded(.down))", "Int((timeIntervalSince1970 / 3_600).rounded())"),
    Mutant("stretchnotclosed", G, "first = nil", "", mode="stmt"),
    Mutant("stretchendsearly", G, "Date(hour: hour)", "Date(hour: hour - 1)"),
    Mutant("containssearchoffbyone", G, "stretches[middle].end <= date", "stretches[middle].end < date"),
    Mutant("containsstartignored", G, "stretches[low].start <= date", "true"),
    Mutant("spanignored", P, "hour < start + spanHours", "true"),
    Mutant("spanoffbyone", P, "hour < start + spanHours", "hour <= start + spanHours"),
    Mutant("sideignored", P, "(start < firstForecastHour) == (hour < firstForecastHour)", "true"),
    Mutant("lastnotadvanced", P, "last = hour\n                continue", "continue", mode="stmt"),
    Mutant("finalrequestdropped", P, "requests.append(BackfillRequest(hours: start ... last, firstForecastHour: firstForecastHour))", "", mode="stmt", nth=1),
    Mutant("forecastfirsthourtoarchive", P, "hours.lowerBound >= firstForecastHour", "hours.lowerBound > firstForecastHour"),
    Mutant("requestendexclusive", P, "hours.upperBound + 1", "hours.upperBound"),
    Mutant("gmtdayroundedup", P, "(timeIntervalSince1970 / 86_400).rounded(.down)", "(timeIntervalSince1970 / 86_400).rounded(.up)"),
    Mutant("forecastspanshort", P, "92 * 24 * 3_600", "91 * 24 * 3_600", nth=0),
    # The mutant before this one writes a second `92 * 24 * 3_600`; maximumSpan's comes after it.
    Mutant("maximumspanshort", P, "92 * 24 * 3_600", "91 * 24 * 3_600", nth=1),
    Mutant("notcoarse", S, "location.coarse", "location"),
    Mutant("latitudeunrounded", S, "(latitude * 100).rounded() / 100", "latitude"),
    Mutant("longitudeunrounded", S, "(longitude * 100).rounded() / 100", "longitude"),
    Mutant("stationpressure", S, 'URLQueryItem(name: "hourly", value: "pressure_msl")', 'URLQueryItem(name: "hourly", value: "surface_pressure")'),
    Mutant("localtimezone", S, 'URLQueryItem(name: "timezone", value: "GMT")', 'URLQueryItem(name: "timezone", value: "auto")'),
    Mutant("enddayfromend", S, "interval.end.addingTimeInterval(-3_600)", "interval.end"),
    Mutant("startdayasend", S, "interval.start.formatted(Self.day)", "lastHour.formatted(Self.day)"),
    Mutant("rejectedasunavailable", S, "WeatherHistoryError.rejected", "WeatherHistoryError.unavailable"),
    # The 429 case's `WeatherHistoryError.unavailable` comes first, then the one the mutant before
    # this writes, then the 5xx case's.
    Mutant("unavailableasrejected", S, "WeatherHistoryError.unavailable", "WeatherHistoryError.rejected", nth=2),
    Mutant("ownerrortranslated", S, "error is WeatherHistoryError", "false"),
    Mutant("toomanyrequestsrejected", S, "refusal == .tooManyRequests", "false"),
    Mutant("decodingfailuretranslated", S, "error is ContentDecodingError", "false"),
    Mutant("acceptlanguagekept", S, 'request.headerFields.setValue(try AcceptLanguage("en"))', "", mode="stmt"),
    Mutant("countunchecked", H, "hourly.time.count == hourly.pressureMSL.count", "true"),
    Mutant("beforeintervalkept", H, "timestamp >= interval.start", "true"),
    Mutant("intervalendkept", H, "timestamp < interval.end", "timestamp <= interval.end"),
    Mutant("hourunparsed", H, 'Date("\\(text):00Z", strategy: .iso8601)', 'Date("2026-01-01T00:00:00Z", strategy: .iso8601)'),
    Mutant("wrongsource", H, ".weather", ".barometer"),
    Mutant("archiveasforecast", E, '#URL("https://archive-api.open-meteo.com/v1/archive")', '#URL("https://api.open-meteo.com/v1/forecast")'),
]
