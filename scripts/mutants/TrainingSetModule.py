# Planted bugs for TrainingSetModule; run with `just mutate TrainingSetModule`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in
# Sources/TrainingSetModule/<file> (or `nth=` picks one), and mode="stmt" replaces whole statements
# rather than an expression. Every mutant must be caught; one that survives needs a test, or a note
# here saying why it is equivalent to the original.
#
# Known equivalent mutants (they survive by design): none planted.
#
# Not planted: PublicHolidays' GMT stand-in date (the epoch) and its weekday's `?? .sunday`; every
# year, month and day of the Gregorian calendar names a date and a weekday from 1 to 7, so neither
# fallback runs.
#
# Not planted: HealthLevels' fallback for a kind without a series; init makes one for every kind,
# so it never runs.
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

# Not planted: Sample's family for another source's reading (`source == .barometer ? deviceFamily
# : nil` as `deviceFamily`): PressureReading already gives no family to any reading but the
# barometer's, and an hour summed up is always the barometer's.
T = "TrainingSet.swift"
H = "HourlyLevels.swift"
F = "SeriesFeatures.swift"
C = "ConditionVariable.swift"
CF = "ConditionFeatures.swift"
P = "PrecipitationFeatures.swift"
W = "WeatherConditionsFeatures.swift"
AV = "AirQualityVariable.swift"
AF = "AirQualityFeatures.swift"
SD = "SolarDay.swift"
FF = "ForecastFeatures.swift"
PH = "PublicHolidays.swift"
TF = "TimeFeatures.swift"
DF = "DaylightFeatures.swift"
TV = "TravelFeatures.swift"
SF = "ScheduleFeatures.swift"
LT = "LocationTrack.swift"
HS = "HealthSeries.swift"
HL = "HealthLevels.swift"
HF = "HealthFeatures.swift"
HB = "HealthBaselines.swift"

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
    Mutant("tiehighest", H, "(kept.standing, kept.time, -kept.value) >= (sample.standing, sample.time, -sample.value)", "(kept.standing, kept.time, kept.value) >= (sample.standing, sample.time, sample.value)"),
    Mutant("earliestcounts", H, "(kept.standing, kept.time, -kept.value) >= (sample.standing, sample.time, -sample.value)", "(kept.standing, kept.time, kept.value) <= (sample.standing, sample.time, sample.value)"),
    Mutant("firstcounts", H, "(kept.standing, kept.time, -kept.value) >= (sample.standing, sample.time, -sample.value)", "true"),
    Mutant("familystandingignored", H, "(kept.standing, kept.time, -kept.value) >= (sample.standing, sample.time, -sample.value)", "(kept.time, -kept.value) >= (sample.time, -sample.value)"),
    Mutant("ipadstandsfirst", H, "deviceFamily == .iPad ? 0 : 1", "deviceFamily == .iPad ? 1 : 0"),
    # A change only within one device family at one place.
    Mutant("acrossfamilies", H, "now.deviceFamily == then.deviceFamily", "true"),
    Mutant("acrossplaces", H, "Coordinate.areSamePlace(now.place, then.place)", "true"),
    Mutant("changereversed", H, "now.value - then.value", "then.value - now.value"),
    Mutant("familynotsampled", H, "self.deviceFamily = source == .barometer ? deviceFamily : nil", "self.deviceFamily = nil", mode="stmt"),
    Mutant("placenotsampled", H, "self.place = source == .barometer ? place : nil", "self.place = nil", mode="stmt"),
    Mutant("weatherplaced", H, "source == .barometer ? place : nil", "place"),
    Mutant("placenottimed", H, "TimedValue(time: time, value: hectopascals, deviceFamily: deviceFamily, place: place)",
           "TimedValue(time: time, value: hectopascals, deviceFamily: deviceFamily)"),
    Mutant("ownlocationsonly", T, "entries.map(\\.reading).places()", "entries.map(\\.reading.location)"),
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
    Mutant("ratetwohours", F, "levels.change(at: hour, since: 1)", "levels.change(at: hour, since: 2)"),
    Mutant("threefourhours", F, "levels.change(at: hour, since: 3)", "levels.change(at: hour, since: 4)"),
    Mutant("sixfivehours", F, "levels.change(at: hour, since: 6)", "levels.change(at: hour, since: 5)"),
    Mutant("twelvehours", F, "levels.change(at: hour, since: 12)", "levels.change(at: hour, since: 11)"),
    Mutant("twentyfourhours", F, "levels.change(at: hour, since: 24)", "levels.change(at: hour, since: 23)"),
    # The weather's conditions.
    Mutant("noconditions", T, "TrainingExample.WeatherConditionsFeatures(levels: conditions, at: hour)", "TrainingExample.WeatherConditionsFeatures()"),
    Mutant("conditionstolerance", T, "Self.weatherTolerance", "Self.barometerTolerance", nth=1),
    Mutant("conditionsanysource", C, "reading.source == .weather", "true"),
    Mutant("conditionsdamageddates", C, "Sample.dates.contains(timestamp.timeIntervalSince1970)", "true"),
    Mutant(
        "conditionsdatesfloor", C,
        "Sample.dates.contains(timestamp.timeIntervalSince1970)",
        "(Sample.dates.lowerBound - 1 ... Sample.dates.upperBound).contains(timestamp.timeIntervalSince1970)",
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
    # The sun (SolarDay.swift): the NOAA equations' zenith, the polar cases, the hour angle and the
    # equation of time.
    Mutant("zenithwithoutrefraction", SD, "cos(90.833 * .pi / 180)", "cos(90 * .pi / 180)"),
    Mutant("polarnightasday", SD, "course = .polarNight", "course = .polarDay", mode="stmt"),
    # After polarnightasday, whose new text is this one's old.
    Mutant("polardayasnight", SD, "course = .polarDay", "course = .polarNight", mode="stmt", nth=1),
    Mutant("sunrisehalfhourangle", SD, "(noon - 4 * hourAngle) * 60", "(noon - 2 * hourAngle) * 60"),
    Mutant("noonwithoutlongitude", SD, "720 - 4 * longitude - sun.equationOfTime", "720 - sun.equationOfTime"),
    Mutant("equationoftimesign", SD, "720 - 4 * longitude - sun.equationOfTime", "720 - 4 * longitude + sun.equationOfTime"),
    Mutant("polardaylength", SD, "24", "12", nth=2),
    Mutant("sunupatsunset", SD, "sunrise <= date && date < sunset", "sunrise <= date && date <= sunset"),
    Mutant("sunupbeforesunrise", SD, "sunrise <= date && date < sunset", "date < sunset"),
    Mutant("polarnightsunup", SD, "false", "true"),
    Mutant("declinationnoobliquity", SD, "asin(sin(obliquity) * sin(apparentLongitude))", "asin(sin(apparentLongitude))"),
    Mutant("julianepoch", SD, "time / 86_400 + 2_440_587.5", "time / 86_400 + 2_440_588.5"),
    # The holidays (PublicHolidays.swift).
    Mutant("holidayseverywhere", PH, "locale.region == .unitedStates", "true"),
    Mutant("holidaysnowhere", PH, "locale.region == .unitedStates", "false", nth=0),
    Mutant("newyearsnotobservedbefore", PH, "(day.year ... day.year + 1)", "(day.year ... day.year)"),
    Mutant("juneteenthalways", PH, "year >= 2021", "year >= 2020"),
    Mutant("juneteenthfrom2022", PH, "year >= 2021", "year >= 2022"),
    Mutant("veteransdaydropped", PH, "[(1, 1), (7, 4), (11, 11), (12, 25)]", "[(1, 1), (7, 4), (12, 25)]"),
    Mutant("saturdaynotobserved", PH, "adding(days: -1)", "self", nth=0),
    Mutant("sundayobservedsaturday", PH, "adding(days: 1)", "adding(days: -1)"),
    Mutant("mlkdaysecondmonday", PH, "CalendarDay(nth: 3, weekday: .monday, month: 1, year: year)", "CalendarDay(nth: 2, weekday: .monday, month: 1, year: year)"),
    Mutant("thanksgivingonfriday", PH, ".thursday", ".friday"),
    Mutant("labordayinaugust", PH, "CalendarDay(nth: 1, weekday: .monday, month: 9, year: year)", "CalendarDay(nth: 1, weekday: .monday, month: 8, year: year)"),
    Mutant("nthoffsetwithoutwrap", PH, "(weekday.rawValue - first.weekday.rawValue + 7) % 7", "abs(weekday.rawValue - first.weekday.rawValue)"),
    Mutant("lastweekdayoffsetreversed", PH, "(last.weekday.rawValue - weekday.rawValue + 7) % 7", "(weekday.rawValue - last.weekday.rawValue + 7) % 7"),
    Mutant("lastdayofmonthfirstofnext", PH, "next.adding(days: -1)", "next"),
    # The time (TimeFeatures.swift).
    Mutant("minutesignored", TF, "Double(parts.hour ?? 0) + Double(parts.minute ?? 0) / 60", "Double(parts.hour ?? 0)"),
    Mutant("hourcircletwelve", TF, "2 * Double.pi * hour / 24", "2 * Double.pi * hour / 12"),
    Mutant("weekdayfromone", TF, "Double((parts.weekday ?? 1) - 1) / 7", "Double(parts.weekday ?? 1) / 7"),
    Mutant("hourcosineassine", TF, "cos(hourAngle)", "sin(hourAngle)"),
    Mutant("weekendnever", TF, "calendar.isDateInWeekend(date)", "false"),
    Mutant("holidayunknownasnone", TF, "holidays.map { $0.contains(CalendarDay(date, in: calendar)) }", "holidays.map { $0.contains(CalendarDay(date, in: calendar)) } ?? false"),
    # After holidayunknownasnone, whose new text holds this one's old first.
    Mutant("holidaysinutc", TF, "$0.contains(CalendarDay(date, in: calendar))", "$0.contains(CalendarDay(date, in: TrainingSet.gregorianInGMT))", nth=1),
    # The daylight (DaylightFeatures.swift).
    Mutant("solardateinutc", DF, "date.timeIntervalSince1970 + longitude / 15 * 3_600", "date.timeIntervalSince1970"),
    Mutant("sunrisesassunset", DF, "(Self.hoursAfterMidnight(of: sunrise, in: calendar), Self.hoursAfterMidnight(of: sunset, in: calendar))", "(Self.hoursAfterMidnight(of: sunset, in: calendar), Self.hoursAfterMidnight(of: sunset, in: calendar))"),
    Mutant("clockinutc", DF, "date.timeIntervalSince(calendar.startOfDay(for: date)) / 3_600", "date.timeIntervalSince(TrainingSet.gregorianInGMT.startOfDay(for: date)) / 3_600"),
    # The travel (TravelFeatures.swift, LocationTrack.swift).
    Mutant("threedaysasone", TV, "track.timeZoneShift(at: hour, overHours: 72)", "track.timeZoneShift(at: hour, overHours: 24)"),
    Mutant("elevationovertwelvehours", TV, "track.elevationChange(at: hour, overHours: 24)", "track.elevationChange(at: hour, overHours: 12)"),
    Mutant("shiftthresholdone", LT, "Self.shortestTimeZoneShift", "1"),
    Mutant("elevationthresholdhigher", LT, "Self.smallestElevationChange", "501"),
    Mutant("thresholdinclusive", LT, "abs(widest) < threshold ? 0 : widest", "abs(widest) <= threshold ? 0 : widest"),
    # The elevation's window first: its new text doesn't hold the old, so the shift's window stays
    # the first occurrence, and the window after it the original elevation's.
    Mutant("windowshort", LT, "hour - hours ..< hour", "hour - hours + 1 ..< hour", nth=1),
    Mutant("windowincludesnow", LT, "hour - hours ..< hour", "hour - hours ..< hour + 1", nth=0),
    Mutant("shiftsigned", LT, "Self.wrapped(now - $0.solarOffset)", "Self.wrapped($0.solarOffset - now)"),
    Mutant("shiftnotwrapped", LT, "Self.wrapped(now - $0.solarOffset)", "now - $0.solarOffset"),
    Mutant("widestlatestonties", LT, "changes.reversed().max(by: { abs($0) < abs($1) })", "changes.max(by: { abs($0) < abs($1) })"),
    Mutant("widestnarrowest", LT, "changes.reversed().max(by: { abs($0) < abs($1) })", "changes.reversed().min(by: { abs($0) < abs($1) })"),
    Mutant("wrapattwelve", LT, "turned <= 0 ? turned + 24 : turned", "turned < 0 ? turned + 24 : turned"),
    Mutant("solaroffsethalf", LT, "longitude / 15", "longitude / 30"),
    Mutant("latitudeunbounded", LT, "(-90 ... 90).contains(latitude)", "latitude.isFinite"),
    Mutant("longitudeunbounded", LT, "(-180 ... 180).contains(longitude)", "longitude.isFinite"),
    Mutant("elevationfrombarometer", LT, "reading.source != .weather", "false"),
    Mutant("elevationinfeet", LT, "reading.elevation?.converted(to: .meters).value", "reading.elevation?.value"),
    Mutant("everestallowed", LT, "(-500 ... 9_000).contains(meters)", "(-500 ... 10_000).contains(meters)"),
    Mutant("deadseafloorhigher", LT, "(-500 ... 9_000).contains(meters)", "(-499 ... 9_000).contains(meters)"),
    Mutant("deadseafloorlower", LT, "(-500 ... 9_000).contains(meters)", "(-501 ... 9_000).contains(meters)"),
    # A missing height borrowed from the same place (LocationTrack.swift).
    Mutant("noborrowing", LT, "            elevation = .missing", "            elevation = .ignored", mode="stmt"),
    Mutant("highestborrowed", LT, "min(lowest[reading.location] ?? height, height)", "max(lowest[reading.location] ?? height, height)"),
    # nth=2: the barometer's `.ignored` is the first, and noborrowing, applied before, puts its own
    # `.ignored` in second, so the damaged height's is the third.
    Mutant("damagedborrows", LT, "            elevation = .ignored", "            elevation = .missing", mode="stmt", nth=2),
    Mutant("borrowedfromanyplace", LT, "heights[reading.location]", "heights.values.min()"),
    Mutant("locationtoleranceignored", LT, "guard HourlyLevels.time(ofHour: hour) - reading.time <= tolerance else { return }", "", mode="stmt"),
    Mutant(
        "earliestlocationkept",
        LT,
        "(kept.time, -kept.location.latitude, -kept.location.longitude)\n                >= (reading.time, -reading.location.latitude, -reading.location.longitude)",
        "(kept.time, -kept.location.latitude, -kept.location.longitude)\n                <= (reading.time, -reading.location.latitude, -reading.location.longitude)",
    ),
    # The calendar's day and the next (ScheduleFeatures.swift).
    Mutant("tomorrowastoday", SF, "next.flatMap { load[CalendarDay($0, in: calendar)] }", "load[CalendarDay(date, in: calendar)]"),
    Mutant("todayinutc", SF, "load[CalendarDay(date, in: calendar)]", "load[CalendarDay(date, in: TrainingSet.gregorianInGMT)]", nth=0),
    # The context in each example (TrainingSet.swift).
    Mutant("daylightwithoutlocation", T, "track[hour].map { TrainingExample.DaylightFeatures(at: date, location: $0, in: calendar) }", "Optional(TrainingExample.DaylightFeatures(at: date, location: track[hour] ?? Coordinate(latitude: 0, longitude: 0), in: calendar))"),
    Mutant("holidaysdropped", T, "TrainingExample.TimeFeatures(date, in: calendar, holidays: holidays)", "TrainingExample.TimeFeatures(date, in: calendar, holidays: nil)"),
    Mutant("defaultcalendarlocal", T, "calendar.timeZone = .gmt", "calendar.timeZone = TimeZone(identifier: \"America/Denver\") ?? .gmt", mode="stmt"),
    # A forecast's location left out of the track (LocationTrack.swift).
    Mutant("forecastplaced", LT, "reading.source != .forecast", "true"),

    # Health: the series' windows and what they reduce to (HealthSeries.swift).
    Mutant("healthwindowlowerclosed", HS, "$0 > lower", "$0 >= lower"),
    Mutant("healthwindowupperopen", HS, "$0 > upper", "$0 >= upper"),
    Mutant("healthsumemptyzero", HS, "window.isEmpty ? nil : sums[window.upperBound] - sums[window.lowerBound]", "sums[window.upperBound] - sums[window.lowerBound]"),
    # The original, after healthsumemptyzero's new text holds a copy first.
    Mutant("healthsumoffbyone", HS, "sums[window.upperBound] - sums[window.lowerBound]", "sums[window.upperBound] - sums[max(0, window.lowerBound - 1)]", nth=1),
    Mutant("healthmeanasum", HS, "$0 / Double(window.count)", "$0"),
    Mutant("healthcountemptyzero", HS, "window.isEmpty ? nil : window.count", "window.count"),
    Mutant("healthlatesthighest", HS, "return values[Self.firstIndex(in: times) { $0 >= time }]", "return values[last]", mode="stmt"),
    Mutant("healthlatestfirst", HS, "window.last", "window.first", nth=0),
    Mutant("healthpositiveincludeszero", HS, "values[window].contains { $0 > 0 }", "values[window].contains { $0 >= 0 }"),
    Mutant("sleepoverlapstwice", HS, "covered += span.end - max(span.start, reach)", "covered += span.end - span.start", mode="stmt"),
    Mutant("sleepunsorted", HS, "$0.start < $1.start", "$0.start > $1.start"),
    Mutant("sleepreachkept", HS, "reach = span.end", "reach = max(reach, span.start)", mode="stmt"),
    # The main sleep: sessions of records less than 2 hours apart, the longest over within 18 hours.
    Mutant("sleepunderwaycounts", HS, "underWayStart.map { sessionStart(last: ended - 1, earliest: $0, gap: gap) - 1 } ?? ended - 1", "ended - 1"),
    Mutant("sleepbegunafterunderway", HS, "starts[$0] <= time", "true"),
    Mutant("sleeplongestsamplezero", HS, "kept.map { $0.time - $0.start }.max() ?? 0", "0"),
    Mutant("sleepgapclosed", HS, "times[first - 1] > reach - gap", "times[first - 1] >= reach - gap"),
    Mutant("sleepreachlatest", HS, "reach = min(reach, starts[first])", "reach = starts[first]", mode="stmt"),
    Mutant("sleepspanclosed", HS, "times[last] > time - span", "times[last] >= time - span"),
    Mutant("sleeplatestsession", HS, "longest = max(longest ?? asleep, asleep)", "longest = longest ?? asleep", mode="stmt"),
    Mutant("periodrunsplitonnone", HS, "zip(times, values).filter { $0.1 > 0 }", "zip(times, values).filter { $0.1 >= 0 }"),
    Mutant("periodeveryflowastart", HS, "index == 0 || time - positive[index - 1] > gap ? time : nil", "time"),
    Mutant("periodgapclosed", HS, "time - positive[index - 1] > gap", "time - positive[index - 1] >= gap"),
    Mutant("healthsortedbyvaluefirst", HS, "($0.time, $0.value) < ($1.time, $1.value)", "($0.time, -$0.value) < ($1.time, -$1.value)"),
    Mutant("healthinfinitekept", HS, "sample.value.isFinite", "true"),
    Mutant("healthbackwardskept", HS, "end >= start", "true"),
    Mutant("healthcountsfromstart", HS, "time = countsFromEnd ? end : start", "time = start", mode="stmt"),
    Mutant("healthcountsfromend", HS, "time = countsFromEnd ? end : start", "time = end", mode="stmt"),
    # Which kinds count from their start (HealthLevels.swift).
    # Each mutant below keeps the ones before it, each holding a copy of the original first.
    Mutant("flowfromitsend", HL, "type.countsFromItsEnd", "type.countsFromItsEnd || type == .menstrualFlow"),
    Mutant("moodfromitsend", HL, "type.countsFromItsEnd", "type.countsFromItsEnd || type == .stateOfMind", nth=1),
    Mutant("symptomsfromtheirend", HL, "type.countsFromItsEnd", "type.countsFromItsEnd || type == .nausea", nth=2),
    Mutant("sleepfromitsstart", HL, "type.countsFromItsEnd", "type.countsFromItsEnd && type != .sleep", nth=3),
    Mutant("periodgaponeday", HL, "2 * 24 * 60 * 60", "1 * 24 * 60 * 60"),
    # Each feature from its own kind and window (HealthFeatures.swift).
    Mutant("healthwindowtwodays", HF, "time - Self.day", "time - 2 * Self.day"),
    Mutant("sleepinminutes", HF, "$0 / HourlyLevels.secondsPerHour", "$0 / 60"),
    Mutant("restingasvariability", HF, "level(.restingHeartRate)", "level(.heartRateVariability)"),
    Mutant("respiratorydropped", HF, "level(.respiratoryRate)", "nil"),
    Mutant("oxygenasrespiratory", HF, "level(.oxygenSaturation)", "level(.respiratoryRate)"),
    Mutant("wristtemperaturedropped", HF, "level(.wristTemperature)", "nil"),
    Mutant("stepsmean", HF, "levels[.steps].sum(of: window(.steps))", "levels[.steps].mean(of: window(.steps))"),
    # A mutant that reads another kind's series holds a copy of that kind's text first, so the one
    # dropping that kind names the second copy, the original.
    Mutant("exerciseasdaylight", HF, "levels[.exerciseTime].sum(of: window(.exerciseTime))", "levels[.timeInDaylight].sum(of: window(.timeInDaylight))"),
    Mutant("audiosum", HF, "levels[.environmentalAudioExposure].mean(of: window(.environmentalAudioExposure))", "levels[.environmentalAudioExposure].sum(of: window(.environmentalAudioExposure))"),
    Mutant("daylightdropped", HF, "levels[.timeInDaylight].sum(of: window(.timeInDaylight))", "nil", nth=1),
    Mutant("caffeineaswater", HF, "levels[.caffeine].sum(of: window(.caffeine))", "levels[.water].sum(of: window(.water))"),
    Mutant("alcoholdropped", HF, "levels[.alcoholicBeverages].sum(of: window(.alcoholicBeverages))", "nil"),
    Mutant("waterdropped", HF, "levels[.water].sum(of: window(.water))", "nil", nth=1),
    Mutant("valencemean", HF, "levels[.stateOfMind].latest(in: window(.stateOfMind))", "levels[.stateOfMind].mean(of: window(.stateOfMind))"),
    Mutant("nauseaasfatigue", HF, "count(.nausea)", "count(.fatigue)"),
    Mutant("dizzinessdropped", HF, "count(.dizziness)", "nil"),
    Mutant("fatiguedropped", HF, "count(.fatigue)", "nil", nth=1),
    Mutant("appetiteasmood", HF, "count(.appetiteChanges)", "count(.moodChanges)"),
    Mutant("mooddropped", HF, "count(.moodChanges)", "nil", nth=1),
    Mutant("periodspanthirty", HF, "days <= periodSpanInDays", "days <= periodSpanInDays / 2"),
    Mutant("periodspanopen", HF, "days <= periodSpanInDays", "days < periodSpanInDays", nth=1),
    Mutant("periodfuturestart", HF, "HealthSeries.firstIndex(in: periodStarts) { $0 > time }", "HealthSeries.firstIndex(in: periodStarts) { $0 > time + Self.day }"),
    Mutant("periodfirststart", HF, "periodStarts[after - 1]", "periodStarts[0]"),
    Mutant("flowdayutc", HF, "calendar.startOfDay(for: Date(timeIntervalSince1970: time))", "TrainingSet.gregorianInGMT.startOfDay(for: Date(timeIntervalSince1970: time))"),
    Mutant("flowmidnightleftout", HF, "flow.window(after: dayStart.nextDown, through: time)", "flow.window(after: dayStart, through: time)"),
    # Whether the person keeps track, from the 60 days before the hour's day alone. Each holds a copy
    # of the original first.
    Mutant("flowuntrackedanswered", HF, "!flow.window(after: dayStart - periodSpanInDays * day, through: dayStart.nextDown).isEmpty", "true"),
    Mutant("flowtrackedtoday", HF, "flow.window(after: dayStart - periodSpanInDays * day, through: dayStart.nextDown)", "flow.window(after: dayStart - periodSpanInDays * day, through: time)"),
    Mutant("flowtrackspanclosed", HF, "dayStart - periodSpanInDays * day", "(dayStart - periodSpanInDays * day).nextDown", nth=1),
    Mutant("levelchangesigned", HF, "earlier.map { level - $0 }", "earlier.map { $0 - level }"),
    Mutant("levelchangesameday", HF, "series.window(after: time - 2 * day, through: time - day)", "series.window(after: time - 2 * day, through: time)"),
    Mutant("levelearliest", HF, "series.window(after: time - day, through: time)", "series.window(after: time - day, through: time - day / 2)"),
    # The examples read the Health data given (TrainingSet.swift).
    Mutant("healthignored", T, "HealthLevels(health)", "HealthLevels(HealthSamples())"),
    # An hour's estimate passed over once a reading supersedes it (MT-68).
    Mutant("supersedednotremoved", T, "entries.removingSuperseded()", "Array(entries)"),
    # What follows each hour (ForecastFeatures.swift).
    Mutant("aheadsixattwelve", FF, "levels[hour + 6].map { $0 - level }", "levels[hour + 12].map { $0 - level }"),
    # The second, the twelve-hour change's own; aheadsixattwelve's replacement holds the first.
    Mutant("aheadsigned", FF, "levels[hour + 12].map { $0 - level }", "levels[hour + 12].map { level - $0 }", nth=1),
    Mutant("aheadtwentythree", FF, "hour + 24", "hour + 23"),
    Mutant("lowlasttie", FF, "later < lowLevel", "later <= lowLevel"),
    Mutant("lowhalfday", FF, "1 ... Self.hours", "1 ... 12"),
    Mutant("lowincludesnow", FF, "1 ... Self.hours", "0 ... Self.hours"),
    Mutant("lowaslevel", FF, "lowLevel - level", "lowLevel"),
    Mutant("lowhoursoffbyone", FF, "hoursToLow = offset", "hoursToLow = offset - 1", mode="stmt"),
    Mutant("forecastoverhistory", FF, "history[hour] ?? forecast[hour]", "forecast[hour] ?? history[hour]"),
    Mutant("forecastignored", FF, "history[hour] ?? forecast[hour]", "history[hour]"),
    Mutant("humidityastemperature", FF, "ChangesAhead(levels: ahead.humidity, after: hour)", "ChangesAhead(levels: ahead.temperature, after: hour)"),
    Mutant("lowoftemperature", FF, "LowAhead(levels: ahead.pressure, after: hour)", "LowAhead(levels: ahead.temperature, after: hour)"),
    Mutant("forecastsourceunchecked", FF, "forecast.filter { $0.source == .forecast }", "forecast"),
    Mutant("forecasttemperatureashumidity", FF, "forecastConditions[.temperature]", "forecastConditions[.relativeHumidity]"),

    # Medication doses: each group's series (HealthLevels.swift).
    Mutant("dosesgroupsignored", HL, "$0.scheduleType == scheduleType", "true"),
    Mutant("dosesfromtheirend", HL, "HealthSample(start: $0.date, end: $0.date, value: 1)", "HealthSample(start: $0.date.addingTimeInterval(-3600), end: $0.date, value: 1)"),
    Mutant("dosesasneededasscheduled", HL, "HealthSeries(doses: $0, of: .asNeeded)", "HealthSeries(doses: $0, of: .schedule)"),
    # Doses not read read as none taken: counts of 0 where they should be missing.
    Mutant("dosesnotreadasnone", HL, "samples.medicationDoses.map { HealthSeries(doses: $0, of: .schedule) }", "Optional(HealthSeries(doses: samples.medicationDoses ?? [], of: .schedule))"),
    Mutant("latesttimefirst", HS, "window.last.map { times[$0] }", "window.first.map { times[$0] }"),
    # Each dose feature's window (HealthFeatures.swift). A mutant whose old another one holds comes
    # first, so the other finds its old once, in this one's else branch.
    Mutant("scheduledcountdropped", HF, "scheduled.map { $0.window(after: dayBefore, through: time).count }", "nil"),
    Mutant("scheduledcounttwodays", HF, "$0.window(after: dayBefore, through: time).count", "$0.window(after: dayBefore - Self.day, through: time).count"),
    Mutant("scheduledlatestinday", HF, "$0.window(after: time - Self.scheduledDoseSpan, through: time)", "$0.window(after: dayBefore, through: time)"),
    Mutant("scheduledspanforever", HF, "time - Self.scheduledDoseSpan", "-Double.greatestFiniteMagnitude"),
    Mutant("scheduledspanoneday", HF, "3 * day", "1 * day"),
    Mutant("dosehoursinseconds", HF, "(time - doseTime) / HourlyLevels.secondsPerHour", "(time - doseTime)"),
    # The as-needed doses' guard: a day whatever the horizon, or none at all.
    Mutant("asneededguardaday", HF, "time - horizon", "dayBefore"),
    Mutant("asneededcountdropped", HF, "asNeeded.map { $0.window(after: asNeededEnd - Self.asNeededDoseSpan, through: asNeededEnd).count }", "nil"),
    Mutant("asneededuptothehour", HF, "$0.window(after: asNeededEnd - Self.asNeededDoseSpan, through: asNeededEnd).count", "$0.window(after: asNeededEnd - Self.asNeededDoseSpan, through: time).count"),
    Mutant("asneededlatestdropped", HF, "$0.latestTime(in: $0.window(after: asNeededEnd - Self.asNeededDoseSpan, through: asNeededEnd))", "nil"),
    # The same old as asneededlatestdropped, found once in its else branch.
    Mutant("asneededlatestuptothehour", HF, "$0.latestTime(in: $0.window(after: asNeededEnd - Self.asNeededDoseSpan, through: asNeededEnd))", "$0.latestTime(in: $0.window(after: asNeededEnd - Self.asNeededDoseSpan, through: time))"),
    Mutant("asneededspanweek", HF, "30 * day", "7 * day"),
    # The baselines: the 30 days before the day up to the hour, a median of 7 or more.
    Mutant("baselineincludeslastday", HB, "1 ... Self.days", "0 ... Self.days - 1"),
    Mutant("baselinedays29", HB, "30", "29", nth=4),
    Mutant("baselinefewest6", HB, "7", "6", nth=2),
    Mutant("baselinefewestgt", HB, "values.count >= fewestDays", "values.count > fewestDays"),
    Mutant("baselineevenupper", HB, "(sorted[middle - 1] + sorted[middle]) / 2", "sorted[middle]"),
    Mutant("baselinemean", HB, "values.sorted()", "[Double](repeating: values.reduce(0, +) / Double(values.count), count: values.count)"),
    Mutant("baselinelatestsum", HB, "series.latest(in: series.window(after: $0.after, through: $0.through))", "series.sum(of: series.window(after: $0.after, through: $0.through))"),
    Mutant("baselinestepszero", HB, "Self.median(sums(.steps).compactMap(\\.self))", "Self.median(sums(.steps).map { $0 ?? 0 })"),
    Mutant("baselineloggedskipsempty", HB, "days[...earliest].map { $0 ?? 0 }", "days[...earliest].compactMap(\\.self)"),
    # The same text as baselineloggedskipsempty's, found again in its else branch.
    Mutant("baselineloggedall", HB, "days[...earliest]", "days[...]", nth=1),
    Mutant("baselinehrvreadsrhr", HB, "latest(.heartRateVariability)", "latest(.restingHeartRate)"),
    Mutant("baselinewristreadsrhr", HB, "latest(.wristTemperature)", "latest(.restingHeartRate)"),
    Mutant("baselinedrinksreadcaffeine", HB, "logged(.alcoholicBeverages)", "logged(.caffeine)"),
    Mutant("baselinedropped", HF, "HealthBaselines(levels: levels, at: time)", "HealthBaselines()"),
]
