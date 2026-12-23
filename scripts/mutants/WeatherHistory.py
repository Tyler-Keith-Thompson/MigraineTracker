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
H = "HourlyWeather.swift"
E = "WeatherHistoryEndpoint.swift"
F = "WeatherForecastService.swift"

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
    Mutant("timerequested", H, "$0 != .time", "true"),
    Mutant("stationpressure", H, "$0.rawValue", '$0 == .pressureMSL ? "surface_pressure" : $0.rawValue'),
    Mutant("fahrenheit", H, 'URLQueryItem(name: "temperature_unit", value: "celsius")', 'URLQueryItem(name: "temperature_unit", value: "fahrenheit")'),
    Mutant("milesanhour", H, 'URLQueryItem(name: "wind_speed_unit", value: "kmh")', 'URLQueryItem(name: "wind_speed_unit", value: "mph")'),
    Mutant("inches", H, 'URLQueryItem(name: "precipitation_unit", value: "mm")', 'URLQueryItem(name: "precipitation_unit", value: "inch")'),
    Mutant("localtimezone", H, 'URLQueryItem(name: "timezone", value: "GMT")', 'URLQueryItem(name: "timezone", value: "auto")'),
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
    Mutant("unitsunchecked", H, "hourly.isIn(hourlyUnits)", "true"),
    Mutant("alignmentunchecked", H, "hourly.isAligned", "true"),
    Mutant("pressurenotaseries", H, "conditions.compactMapValues { $0 }.merging([.pressureMSL: pressureMSL]) { $1 }", "conditions.compactMapValues { $0 }"),
    # The gusts' value in the series' literal: the fourth `windGusts` in the file, after the
    # property, its coding key and the literal's own key.
    Mutant("gustsnotaseries", H, "windGusts", "Optional<[Double?]>.none", nth=3),
    # After pressurenotaseries, the text is there in its new expression, then in the old one that runs.
    Mutant("absentseriesrequired", H, "conditions.compactMapValues { $0 }", "conditions.mapValues { $0 ?? [] }", nth=1),
    Mutant("absentunitaccepted", H, "units.unit(of: $0) == HourlyUnits.requested[$0]", "units.unit(of: $0) == nil || units.unit(of: $0) == HourlyUnits.requested[$0]"),
    Mutant("alignedwithpressure", H, "$0.count == time.count", "$0.count == pressureMSL.count"),
    # Each value lost first, then the swaps and units, so each mutant's text is still there, once,
    # when it is planted.
    Mutant("dewpointlost", H, "dewPoint?[index].map { Measurement(value: $0, unit: .celsius) }", "nil"),
    Mutant("apparentlost", H, "apparentTemperature?[index].map { Measurement(value: $0, unit: .celsius) }", "nil"),
    Mutant("gustslost", H, "windGusts?[index].map { Measurement(value: $0, unit: .kilometersPerHour) }", "nil"),
    Mutant("precipitationlost", H, "precipitation?[index].map { Measurement(value: $0, unit: .millimeters) }", "nil"),
    Mutant("cloudlost", H, "cloudCover?[index]", "nil"),
    Mutant("temperatureasapparent", H, "temperature?[index]", "apparentTemperature?[index]"),
    Mutant("humidityascloud", H, "relativeHumidity?[index]", "cloudCover?[index]"),
    Mutant("windaswindgusts", H, "windSpeed?[index]", "windGusts?[index]"),
    Mutant("conditionsinfahrenheit", H, "Measurement(value: $0, unit: .celsius)", "Measurement(value: $0, unit: UnitTemperature.fahrenheit)", nth=0),
    Mutant("windinmeterspersecond", H, "Measurement(value: $0, unit: .kilometersPerHour)", "Measurement(value: $0, unit: UnitSpeed.metersPerSecond)", nth=0),
    Mutant("precipitationininches", H, "Measurement(value: $0, unit: .millimeters)", "Measurement(value: $0, unit: UnitLength.inches)"),
    # The requested units in order: hPa, then the temperature's °C, the dew point's and the
    # apparent temperature's; km/h the wind's, then the gusts'.
    Mutant("fahrenheitaccepted", H, '"°C"', '"°F"', nth=0),
    Mutant("gustunitaccepted", H, '"km/h"', '"mp/h"', nth=1),
    Mutant("beforeintervalkept", S, "interval.start ..< interval.end", "Date.distantPast ..< interval.end"),
    # After beforeintervalkept, whose new text doesn't hold this one's old.
    Mutant("intervalendkept", S, "interval.start ..< interval.end", "interval.start ..< interval.end.addingTimeInterval(1)"),
    Mutant("hourunparsed", H, 'Date("\\(text):00Z", strategy: .iso8601)', 'Date("2026-01-01T00:00:00Z", strategy: .iso8601)'),
    # `.weather` in Container.weatherHistoryTransport comes first.
    Mutant("wrongsource", S, ".weather", ".barometer", nth=1),
    Mutant("archiveasforecast", E, '#URL("https://archive-api.open-meteo.com/v1/archive")', '#URL("https://api.open-meteo.com/v1/forecast")'),
    # The ground's height the answer gives.
    Mutant("elevationdropped", H, "elevation.map { Measurement(value: $0, unit: .meters) }", "nil"),
    Mutant("elevationinfeet", H, "elevation.map { Measurement(value: $0, unit: .meters) }", "elevation.map { Measurement(value: $0, unit: .feet) }", nth=0),
    # A height that isn't a number costs the height alone (HourlyWeather's init(from:)).
    Mutant("elevationstrict", H, "try? container.decodeIfPresent(Double.self, forKey: .elevation)", "try container.decodeIfPresent(Double.self, forKey: .elevation)"),
    Mutant("elevationnotread", H, "try? container.decodeIfPresent(Double.self, forKey: .elevation)", "nil"),
    # The forecast (WeatherForecastService.swift).
    Mutant("forecastnotcoarse", F, "location.coarse", "location"),
    Mutant("forecastarchive", F, "WeatherHistoryEndpoint.forecast.url", "WeatherHistoryEndpoint.archive.url"),
    Mutant("forecastdaysdropped", F, 'URLQueryItem(name: "forecast_days", value: "7")', 'URLQueryItem(name: "past_days", value: "1")'),
    # The second copy, the original: forecastdaysdropped's replacement holds the first.
    Mutant("pastdayszero", F, 'URLQueryItem(name: "past_days", value: "1")', 'URLQueryItem(name: "past_days", value: "0")', nth=1),
    Mutant("forecastdaysshort", F, '"7"', '"3"'),
    Mutant("forecastsharedqueryleft", F, "HourlyWeather.query(at: location)", '[URLQueryItem(name: "latitude", value: "39.74")]'),
    Mutant("forecastlanguagekept", F, "try $0.namingEnglish()", "$0"),
    # `.forecast` in WeatherHistoryEndpoint.forecast comes first.
    Mutant("forecastasweather", F, ".forecast", ".weather", nth=1),
    Mutant("forecastpasthourskept", F, "firstHour...", "Date.distantPast..."),
    Mutant("forecastcurrenthourdropped", F, "(timeIntervalSince1970 / 3_600).rounded(.down)", "(timeIntervalSince1970 / 3_600).rounded(.up)"),
    # After forecastcurrenthourdropped, whose new text doesn't hold this one's old.
    Mutant("forecasthourrounded", F, "(timeIntervalSince1970 / 3_600).rounded(.down)", "(timeIntervalSince1970 / 3_600).rounded()"),
    Mutant("forecasterrorsuntranslated", F, "WeatherHistoryError.translating", "{ @Sendable (error: any Error) -> any Error in error }"),
]
