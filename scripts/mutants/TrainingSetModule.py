# Planted bugs for TrainingSetModule; run with `just mutate TrainingSetModule`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in
# Sources/TrainingSetModule/<file> (or `nth=` picks one), and mode="stmt" replaces whole statements
# rather than an expression. Every mutant must be caught; one that survives needs a test, or a note
# here saying why it is equivalent to the original.
#
# Known equivalent mutants (they survive by design): none planted.
#
# Not planted: ConditionLevels' fallback for a variable without levels; init makes levels for every
# variable, so the fallback never runs.
#
# Not planted: the migraine starts' date filter swapped for `isFinite`. A finite start past
# `Date.distantFuture` is later than any hour plus any horizon (at most Int.max hours, about 3e22
# seconds, against 1e300), so it labels nothing either way; only NaN, which the filter drops, can
# break the sort.
#
# TrainingSetModule.pins.json beside this file names the tests that caught each mutant; `just mutate`
# writes it, and it is committed. LIMIT, when set, is how many seconds a bundle may run under a
# mutant before it counts as caught (120 by default).

TESTS = ["TrainingSetModuleTests"]

T = "TrainingSet.swift"
H = "HourlyLevels.swift"
F = "SeriesFeatures.swift"
C = "ConditionVariable.swift"
CF = "ConditionFeatures.swift"
P = "PrecipitationFeatures.swift"
W = "WeatherConditionsFeatures.swift"
AV = "AirQualityVariable.swift"
AF = "AirQualityFeatures.swift"

EXAMPLE_HOURS = "weather.hours\n            .filter { hours.contains(Date(timeIntervalSince1970: HourlyLevels.time(ofHour: $0))) }\n            .sorted()"
# The conditions' features of an hour, whole, so a mutant can swap two conditions of one unit,
# which a test of either's values alone can't tell apart.
CONDITIONS_INIT = (
    "            self.init(\n"
    "                temperature: ConditionFeatures(levels: levels[.temperature], at: hour),\n"
    "                dewPoint: ConditionFeatures(levels: levels[.dewPoint], at: hour),\n"
    "                apparentTemperature: ConditionFeatures(levels: levels[.apparentTemperature], at: hour),\n"
    "                relativeHumidity: ConditionFeatures(levels: levels[.relativeHumidity], at: hour),\n"
    "                cloudCover: ConditionFeatures(levels: levels[.cloudCover], at: hour),\n"
    "                windSpeed: ConditionFeatures(levels: levels[.windSpeed], at: hour),\n"
    "                windGusts: ConditionFeatures(levels: levels[.windGusts], at: hour),\n"
    "                precipitation: PrecipitationFeatures(levels: levels[.precipitation], at: hour)\n"
    "            )"
)


def swapped(text, first, second):
    """`text` with the levels of `first` and `second` swapped."""
    return text.replace(f"levels[.{first}]", "levels[.SWAP]").replace(f"levels[.{second}]", f"levels[.{first}]").replace("levels[.SWAP]", f"levels[.{second}]")


STARTS = "migraineStarts.map(\\.timeIntervalSince1970).filter(Sample.dates.contains).sorted()"

MUTANTS = [
    # The horizon.
    Mutant("horizonzero", T, "horizonInHours > 0", "horizonInHours >= 0"),
    Mutant("horizonnegative", T, "horizonInHours > 0", "true"),
    # Before horizonexclusive, which rewrites part of its text.
    Mutant("nolabel", T, "nextStart < starts.endIndex && starts[nextStart] <= time + horizon", "false"),
    Mutant("horizonexclusive", T, "starts[nextStart] <= time + horizon", "starts[nextStart] < time + horizon"),
    Mutant("horizonhourlong", T, "Double(horizonInHours) * HourlyLevels.secondsPerHour", "HourlyLevels.secondsPerHour"),
    # Which starts count, and in what order.
    # The while loop's comparison comes before the label's, which holds the same text.
    Mutant("startatthehour", T, "starts[nextStart] <= time", "starts[nextStart] < time", nth=0),
    Mutant("startsunsorted", T, STARTS, "migraineStarts.map(\\.timeIntervalSince1970).filter(Sample.dates.contains)"),
    Mutant("startsunfiltered", T, STARTS, "migraineStarts.map(\\.timeIntervalSince1970).sorted()"),
    # The hours.
    Mutant("hoursunsorted", T, EXAMPLE_HOURS, "Array(weather.hours\n            .filter { hours.contains(Date(timeIntervalSince1970: HourlyLevels.time(ofHour: $0))) })"),
    # After hoursunsorted, the range check appears in its mutant and in the original; the second is live.
    Mutant("anyhour", T, "hours.contains(Date(timeIntervalSince1970: HourlyLevels.time(ofHour: $0)))", "true", nth=1),
    Mutant("hourlength", H, "3_600", "3_000"),
    # The series.
    Mutant("weatheranysource", T, "$0.source == .weather", "true"),
    Mutant("barometeranysource", T, "$0.source == .barometer", "true"),
    Mutant("nobarometer", T, "TrainingExample.SeriesFeatures(levels: barometer, at: hour)", "nil"),
    Mutant("barometerfromweather", T, "TrainingExample.SeriesFeatures(levels: barometer, at: hour)", "TrainingExample.SeriesFeatures(levels: weather, at: hour)"),
    Mutant("weathertolerancewide", T, "30 * 60", "31 * 60"),
    Mutant("weathertolerancenarrow", T, "30 * 60", "29 * 60"),
    Mutant("barometertolerancewide", T, "5 * 60", "6 * 60"),
    Mutant("barometertolerancenarrow", T, "5 * 60", "4 * 60"),
    # The pressure at an hour.
    Mutant("afterhourcounts", H, "(sample.time / Self.secondsPerHour).rounded(.up)", "(sample.time / Self.secondsPerHour).rounded()"),
    Mutant("toleranceexclusive", H, "Self.time(ofHour: hour) - sample.time <= tolerance", "Self.time(ofHour: hour) - sample.time < tolerance"),
    Mutant("notolerance", H, "Self.time(ofHour: hour) - sample.time <= tolerance", "true"),
    Mutant("tiehighest", H, "(kept.time, -kept.value) >= (sample.time, -sample.value)", "(kept.time, kept.value) >= (sample.time, sample.value)"),
    Mutant("earliestcounts", H, "(kept.time, -kept.value) >= (sample.time, -sample.value)", "(kept.time, kept.value) <= (sample.time, sample.value)"),
    Mutant("firstcounts", H, "(kept.time, -kept.value) >= (sample.time, -sample.value)", "true"),
    # Which entries count.
    Mutant("summaryatstart", H, "hourly.start.addingTimeInterval(HourlyLevels.secondsPerHour)", "hourly.start"),
    Mutant("emptysummary", H, "hourly.count > 0", "hourly.count >= 0"),
    Mutant("anysummary", H, "hourly.count > 0", "true"),
    Mutant("damagedpressures", H, "Self.pressures.contains(hectopascals)", "true"),
    Mutant("zeropressure", H, "Double(0).nextUp ..< 2_000", "0 ..< 2_000"),
    Mutant("ceilingopen", H, "Double(0).nextUp ..< 2_000", "Double(0).nextUp ..< 2_001"),
    Mutant("unconverted", H, "pressure.converted(to: .hectopascals).value", "pressure.value"),
    # Letting any finite date through lets one past the dates an hour can be counted in, which traps
    # converting it to an hour: caught, but by a crash no test can be named for. The floor a second
    # out is caught by a test's failure instead, and pinned.
    Mutant("damageddates", H, "Self.dates.contains(time)", "time.isFinite"),
    Mutant("datesfloor", H, "Self.dates.contains(time)", "(Self.dates.lowerBound - 1 ... Self.dates.upperBound).contains(time)"),
    # The features.
    Mutant("ratetwohours", F, "levels[hour - 1]", "levels[hour - 2]"),
    Mutant("threefourhours", F, "levels[hour - 3]", "levels[hour - 4]"),
    Mutant("sixfivehours", F, "levels[hour - 6]", "levels[hour - 5]"),
    Mutant("twelvehours", F, "levels[hour - 12]", "levels[hour - 11]"),
    Mutant("twentyfourhours", F, "levels[hour - 24]", "levels[hour - 23]"),
    Mutant("ratereversed", F, "level - $0", "$0 - level", nth=0),
    Mutant("threereversed", F, "level - $0", "$0 - level", nth=1),
    Mutant("sixreversed", F, "level - $0", "$0 - level", nth=2),
    Mutant("twelvereversed", F, "level - $0", "$0 - level", nth=3),
    Mutant("twentyfourreversed", F, "level - $0", "$0 - level", nth=4),
    # The weather's conditions.
    Mutant("noconditions", T, "TrainingExample.WeatherConditionsFeatures(levels: conditions, at: hour)", "TrainingExample.WeatherConditionsFeatures()"),
    Mutant("conditionstolerance", T, "Self.weatherTolerance", "Self.barometerTolerance", nth=1),
    Mutant("conditionsanysource", C, "reading.source == .weather", "true"),
    Mutant("conditionsdamageddates", C, "Sample.dates.contains(reading.timestamp.timeIntervalSince1970)", "true"),
    Mutant(
        "conditionsdatesfloor", C,
        "Sample.dates.contains(reading.timestamp.timeIntervalSince1970)",
        "(Sample.dates.lowerBound - 1 ... Sample.dates.upperBound).contains(reading.timestamp.timeIntervalSince1970)",
    ),
    Mutant("implausibleaccepted", C, "value.flatMap { plausible.contains($0) ? $0 : nil }", "value"),
    Mutant("temperatureceiling", C, "-100 ... 100", "-100 ... 101"),
    Mutant("temperaturefloor", C, "-100 ... 100", "-101 ... 100"),
    # The temperatures' range holds the percentages' text, so theirs is the second.
    Mutant("percentceiling", C, "0 ... 100", "0 ... 101", nth=1),
    Mutant("percentfloor", C, "0 ... 100", "-1 ... 100", nth=1),
    Mutant("windceiling", C, "0 ... 500", "0 ... 501", nth=0),
    Mutant("windfloor", C, "0 ... 500", "-1 ... 500", nth=0),
    Mutant("precipitationceiling", C, "0 ... 500", "0 ... 501", nth=1),
    Mutant("precipitationfloor", C, "0 ... 500", "-1 ... 500", nth=1),
    # Each unit's mutant keeps its `old` beside its `new`, so a later one on the same text finds the
    # original copy once.
    Mutant("temperatureunit", C, "conditions.temperature?.converted(to: .celsius).value", "conditions.temperature?.converted(to: .fahrenheit).value"),
    Mutant("dewpointunit", C, "conditions.dewPoint?.converted(to: .celsius).value", "conditions.dewPoint?.converted(to: .fahrenheit).value"),
    Mutant("apparentunit", C, "conditions.apparentTemperature?.converted(to: .celsius).value", "conditions.apparentTemperature?.converted(to: .fahrenheit).value"),
    Mutant("windunit", C, "conditions.windSpeed?.converted(to: .kilometersPerHour).value", "conditions.windSpeed?.converted(to: .metersPerSecond).value"),
    Mutant("gustsunit", C, "conditions.windGusts?.converted(to: .kilometersPerHour).value", "conditions.windGusts?.converted(to: .metersPerSecond).value"),
    Mutant("precipitationunit", C, "conditions.precipitation?.converted(to: .millimeters).value", "conditions.precipitation?.converted(to: .centimeters).value"),
    Mutant("dewpointastemperature", C, "conditions.dewPoint?.converted(to: .celsius).value", "conditions.temperature?.converted(to: .celsius).value"),
    Mutant("humidityascloudcover", C, "conditions.relativeHumidity", "conditions.cloudCover"),
    Mutant("gustsaswind", C, "conditions.windGusts?.converted(to: .kilometersPerHour).value", "conditions.windSpeed?.converted(to: .kilometersPerHour).value"),
    # Statements first: each wraps the original in its else block, after its own copy and the one
    # before's, so the expressions after them pick the third, the original, with `nth=2`.
    Mutant("humiditycloudcoverswapped", W, CONDITIONS_INIT, swapped(CONDITIONS_INIT, "relativeHumidity", "cloudCover"), mode="stmt"),
    Mutant("windgustsswapped", W, CONDITIONS_INIT, swapped(CONDITIONS_INIT, "windSpeed", "windGusts"), mode="stmt"),
    Mutant("apparentfromtemperature", W, "levels[.apparentTemperature]", "levels[.temperature]", nth=2),
    Mutant("cloudcoverfromhumidity", W, "levels[.cloudCover]", "levels[.relativeHumidity]", nth=2),
    Mutant("conditionthreefourhours", CF, "levels[hour - 3]", "levels[hour - 4]"),
    Mutant("conditionsixfivehours", CF, "levels[hour - 6]", "levels[hour - 5]"),
    Mutant("conditiontwelvehours", CF, "levels[hour - 12]", "levels[hour - 11]"),
    Mutant("conditiontwentyfourhours", CF, "levels[hour - 24]", "levels[hour - 23]"),
    Mutant("conditionthreereversed", CF, "level - $0", "$0 - level", nth=0),
    Mutant("conditionsixreversed", CF, "level - $0", "$0 - level", nth=1),
    Mutant("conditiontwelvereversed", CF, "level - $0", "$0 - level", nth=2),
    Mutant("conditiontwentyfourreversed", CF, "level - $0", "$0 - level", nth=3),
    Mutant("totalthreetwohours", P, "levels.total(over: 3, upTo: hour)", "levels.total(over: 2, upTo: hour)"),
    Mutant("totalsixfivehours", P, "levels.total(over: 6, upTo: hour)", "levels.total(over: 5, upTo: hour)"),
    Mutant("totaltwelvehours", P, "levels.total(over: 12, upTo: hour)", "levels.total(over: 11, upTo: hour)"),
    Mutant("totaltwentyfourhours", P, "levels.total(over: 24, upTo: hour)", "levels.total(over: 23, upTo: hour)"),
    Mutant("totalstartsatone", P, "Optional(0.0)", "Optional(1.0)"),
    Mutant("totalmissingasdry", P, "total.flatMap { total in self[hour - back].map { total + $0 } }", "total.map { total in total + (self[hour - back] ?? 0) }"),
    # After totalmissingasdry, whose new text holds the same subscript.
    Mutant("totalskipsthehour", P, "self[hour - back]", "self[hour - back - 1]", nth=1),
    Mutant("airqualitytolerancegone", T, "AirQualityLevels(readings: entries.compactMap(\\.airQualityReading), tolerance: Self.weatherTolerance)", "AirQualityLevels(readings: entries.compactMap(\\.airQualityReading), tolerance: 0)"),
    Mutant("airqualitybarometercounted", AV, "reading.source == .weather", "true"),
    Mutant(
        "airqualitydatesfloor", AV,
        "Sample.dates.contains(reading.timestamp.timeIntervalSince1970)",
        "(Sample.dates.lowerBound - 1 ... Sample.dates.upperBound).contains(reading.timestamp.timeIntervalSince1970)",
    ),
    Mutant("implausibleairaccepted", AV, "value.flatMap { plausible.contains($0) ? $0 : nil }", "value"),
    Mutant("pollutantceiling", AV, "0 ... 5_000", "0 ... 5_001"),
    Mutant("pollutantfloor", AV, "0 ... 5_000", "-1 ... 5_000"),
    Mutant("indexceiling", AV, "0 ... 1_000", "0 ... 1_001"),
    Mutant("indexfloor", AV, "0 ... 1_000", "-1 ... 1_000"),
    Mutant("pollenceiling", AV, "0 ... 100_000", "0 ... 100_001"),
    Mutant("pollenfloor", AV, "0 ... 100_000", "-1 ... 100_000"),
    Mutant("ozoneasnitrogendioxide", AV, "[pm25, pm10, ozone, nitrogenDioxide, usAirQualityIndex, alderPollen, birchPollen, grassPollen, mugwortPollen, olivePollen, ragweedPollen]", "[pm25, pm10, nitrogenDioxide, nitrogenDioxide, usAirQualityIndex, alderPollen, birchPollen, grassPollen, mugwortPollen, olivePollen, ragweedPollen]"),
    Mutant("indexaspm25", AV, "[pm25, pm10, ozone, nitrogenDioxide, usAirQualityIndex, alderPollen, birchPollen, grassPollen, mugwortPollen, olivePollen, ragweedPollen]", "[pm25, pm10, ozone, nitrogenDioxide, pm25, alderPollen, birchPollen, grassPollen, mugwortPollen, olivePollen, ragweedPollen]"),
    Mutant("ragweedasolive", AV, "[pm25, pm10, ozone, nitrogenDioxide, usAirQualityIndex, alderPollen, birchPollen, grassPollen, mugwortPollen, olivePollen, ragweedPollen]", "[pm25, pm10, ozone, nitrogenDioxide, usAirQualityIndex, alderPollen, birchPollen, grassPollen, mugwortPollen, olivePollen, olivePollen]"),
    Mutant("valueofnextvariable", AV, "airQuality.values[rawValue]", "airQuality.values[(rawValue + 1) % 11]"),
    Mutant("airlevelanhourlate", AF, "levels[hour]", "levels[hour - 1]"),
    Mutant("airchangetwentythreehours", AF, "levels[hour - 24]", "levels[hour - 23]"),
    Mutant("airchangereversed", AF, "level - $0", "$0 - level"),
    Mutant("pm10frompm25", AF, "levels[.pm10]", "levels[.pm25]"),
    Mutant("grassfrombirch", AF, "levels[.grassPollen]", "levels[.birchPollen]"),
]
