# Planted bugs for PressureTimelineModule; run with `just mutate PressureTimelineModule`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in
# Sources/PressureTimelineModule/<file> (or `nth=` picks one), and mode="stmt" replaces whole
# statements rather than an expression. Every mutant must be caught; one that survives needs a test,
# or a note here saying why it is equivalent to the original.
#
# Known equivalent mutants (they survive by design): none planted.
#
# PressureTimelineModule.pins.json beside this file names the tests that caught each mutant;
# `just mutate` writes it, and it is committed. LIMIT, when set, is how many seconds a bundle may run
# under a mutant before it counts as caught (120 by default).

TESTS = ["PressureTimelineModuleTests"]

T = "PressureTimeline.swift"
M = "PressureMoments.swift"
O = "PressureMoment.swift"
S = "TimelineScrub.swift"
B = "BackdatedStart.swift"
C = "ConditionTimeline.swift"
P = "TimedPoint.swift"
F = "PressureTimeline+Forecast.swift"
G = "ConditionTimeline+Forecast.swift"
D = "BarometerDepartures.swift"

LADDER = "[1, 2, 5, 10, 15, 30, 60, 120, 180, 360, 720]"

MUTANTS = [
    # Which entries count.
    Mutant("anysource", T, "reading.source == source", "true"),
    Mutant("weightless", T, "weight > 0", "true"),
    Mutant("damagedcount", T, "PressureTimeline.countedPressures.contains(pressure)", "true"),
    Mutant("zerocounts", T, "Measurement(value: 0, unit: UnitPressure.hectopascals).nextUp", "Measurement(value: 0, unit: UnitPressure.hectopascals)"),
    Mutant("ceilingclosed", T, "Measurement(value: 2_000, unit: UnitPressure.hectopascals)", "Measurement(value: 2_001, unit: UnitPressure.hectopascals)"),
    # How much an hour summed up weighs.
    Mutant("hourweighsone", T, "(hourly.mean, min(hourly.count, 60))", "(hourly.mean, 1)"),
    Mutant("hourunclamped", T, "min(hourly.count, 60)", "hourly.count"),
    Mutant("unweighted", T, "sample.value * sample.weight", "sample.value"),
    Mutant("unconverted", T, "pressure.converted(to: unit.dimension).value", "pressure.value"),
    # The width.
    Mutant("barometerhourly", T, "TimeInterval(60)", "TimeInterval(60 * 60)"),
    # The weather's spacing, which comes before the barometer mutant's new text.
    Mutant("weatherminutely", T, "TimeInterval(60 * 60)", "TimeInterval(60)", nth=0),
    Mutant("noshortest", T, "width >= shortest", "true"),
    Mutant("onetoomany", T, "bucketCount(from: earliest, to: latest, width: width) <= maximumPointCount",
           "bucketCount(from: earliest, to: latest, width: width) < maximumPointCount"),
    Mutant("nofive", T, LADDER, "[1, 2, 10, 15, 30, 60, 120, 180, 360, 720]"),
    Mutant("notwohours", T, LADDER, "[1, 2, 5, 10, 15, 30, 60, 180, 360, 720]"),
    Mutant("notwelvehours", T, LADDER, "[1, 2, 5, 10, 15, 30, 60, 120, 180, 360]"),
    Mutant("daysdown", T, "(latest.timeIntervalSince(earliest) / (day * Double(maximumPointCount))).rounded(.up)",
           "(latest.timeIntervalSince(earliest) / (day * Double(maximumPointCount))).rounded(.down)"),
    Mutant("daystwoatatime", T, "            days += 1", "            days += 2", mode="stmt"),
    Mutant("daysbound", T, "bucketCount(from: earliest, to: latest, width: days * day) > maximumPointCount",
           "bucketCount(from: earliest, to: latest, width: days * day) > maximumPointCount + 1"),
    Mutant("countexclusive", T, "Int(last - first) + 1", "Int(last - first)"),
    Mutant("countfromstart", T, "(earliest.timeIntervalSinceReferenceDate / width).rounded(.down)",
           "(earliest.timeIntervalSinceReferenceDate / width).rounded(.up)"),
    # Buckets and points.
    Mutant("bucketrounded", T, "(time.timeIntervalSinceReferenceDate / width).rounded(.down)", "(time.timeIntervalSinceReferenceDate / width).rounded()"),
    Mutant("pointatend", T, "Date(timeIntervalSinceReferenceDate: bucket * width)", "Date(timeIntervalSinceReferenceDate: (bucket + 1) * width)"),
    Mutant("unsorted", T, "totals.keys.sorted()", "Array(totals.keys)"),
    # Segments.
    Mutant("nogaps", P, "previous.time.addingTimeInterval(width) == point.time", "true"),
    Mutant("alwaysgaps", P, "previous.time.addingTimeInterval(width) == point.time", "false"),
    # The range.
    Mutant("rangefromhighest", T, "lowest ... highest", "highest ... highest"),
    Mutant("rangetolowest", T, "lowest ... highest", "lowest ... lowest"),
    # The moments: their width and span.
    Mutant("widthnarrowest", M, "drawn.max()", "drawn.min()"),
    Mutant("widthfromempty", M, "timelines.filter { !$0.segments.isEmpty }", "timelines"),
    Mutant("spannomigraines", M, "(times + self.migraines).min()", "times.min()"),
    Mutant("spanlatestnomigraines", M, "(times + self.migraines).max()", "times.max()"),
    Mutant("spanshort", M, "latest.bucketStart(width: width) + width", "latest.bucketStart(width: width)"),
    # Which moment a date falls in.
    Mutant("noclamplow", M, "min(max(date, span.start), span.end - width)", "min(date, span.end - width)"),
    Mutant("noclamphigh", M, "min(max(date, span.start), span.end - width)", "max(date, span.start)"),
    Mutant("clamptoend", M, "min(max(date, span.start), span.end - width)", "min(max(date, span.start), span.end)"),
    Mutant("startrounded", M, "(timeIntervalSinceReferenceDate / width).rounded(.down) * width", "(timeIntervalSinceReferenceDate / width).rounded() * width"),
    Mutant("holdsend", M, "start <= date && date < end", "start <= date && date <= end"),
    Mutant("holdsnostart", M, "start <= date && date < end", "start < date && date < end"),
    # The readings.
    Mutant("earlierhour", M, "start - Self.threeHours", "start - 3_600"),
    Mutant(
        "changeanywidth",
        M,
        "width <= Self.threeHours ? series.pressure(in: earlier, continuing: weather) : nil",
        "series.pressure(in: earlier, continuing: weather)",
    ),
    Mutant("changestrict", M, "width <= Self.threeHours", "width < Self.threeHours"),
    Mutant("changereversed", M, "pressure - before.value", "before.value - pressure"),
    Mutant("meanfirst", M, "values.reduce(0, +) / Double(values.count)", "values[0]"),
    Mutant("meansum", M, "values.reduce(0, +) / Double(values.count)", "values.reduce(0, +)"),
    # The barometer's moment is the iPhone's points over the iPad's, its change within one family
    # at one place.
    Mutant("momentfamilyunpreferred", M, "[.iPhone, .iPad, nil]", "[.iPad, .iPhone, nil]"),
    Mutant("momentfamiliesmixed", M, "inside.filter { families[$0] == family }", "inside"),
    Mutant("momentchangeacrossfamilies", M, "before.family == now.family", "true"),
    Mutant("momentchangeacrossplaces", M, "Coordinate.areSamePlace(before.place, now.place)", "true"),
    Mutant("momentplacelatest", M, "counted.first.flatMap { places[$0] }", "counted.last.flatMap { places[$0] }"),
    Mutant("pointplacesdropped", M, "timeline.segments.flatMap { $0.points.map(\\.place) }", "[Coordinate?]()"),
    Mutant("segmentfamiliesdropped", M, "timeline.segments.map(\\.deviceFamily)", "[DeviceFamily?]()"),
    # The timeline's buckets: the iPhone's samples over the iPad's, a segment one family at one place.
    Mutant("bucketfamilyunpreferred", T, "[.iPhone, .iPad, nil]", "[.iPad, .iPhone, nil]"),
    Mutant("segmentacrossfamilies", T, "$0.family == $1.family", "true"),
    Mutant("segmentacrossplaces", T, "Coordinate.areSamePlace($0.point.place, $1.point.place)", "true"),
    Mutant("bucketplacelatest", T, "earliest.map({ sample.time < $0 }) ?? true", "true"),
    Mutant("weatherpointplaced", T, "source == .barometer ? place : nil", "place"),
    Mutant("ownlocationsonly", T, "kept.map(\\.reading).places()", "kept.map(\\.reading.location)"),
    Mutant("summaryfamilydropped", T, "hourly.source == .barometer ? hourly.deviceFamily : nil", "nil"),
    Mutant("allmigraines", M, "migraines.filter(interval.holds)", "migraines"),
    Mutant("unsortedmigraines", M, "migraines.sorted()", "migraines"),
    # Gap edges.
    Mutant("noedges", M, "edge && interval.holds(time)", "false"),
    Mutant("edgeanywhere", M, "edge && interval.holds(time)", "edge"),
    Mutant("lineopensedge", M, "(position == 0 && index > 0)", "(position == 0)"),
    Mutant("lineclosesedge", M, "index < segments.count - 1", "true"),
    Mutant("nostartedge", M, "(position == 0 && index > 0)", "false"),
    # The haptic a moment calls for.
    Mutant("migrainenoimpact", O, "migraines.isEmpty && !isGapEdge", "!isGapEdge"),
    Mutant("edgenoimpact", O, "migraines.isEmpty && !isGapEdge", "migraines.isEmpty"),
    # The scrub.
    Mutant("pulseeverydrag", S, "start == selected", "false"),
    Mutant("pulsenever", S, "start == selected", "true"),
    Mutant("pulsenocount", S, "pulse.count + 1", "pulse.count"),
    Mutant("pulseselection", S, "moment.feedback", "PressureMoment.Feedback.selection"),
    Mutant("dragheld", S, ".scrubbing(start)", "Phase.held(start)"),
    # The lift's, which follows dragheld's new text.
    Mutant("liftclears", S, ".held(start)", "Phase.idle", nth=1),
    Mutant("steppulses", S, "return TimelineScrub(phase: .held(moment.interval.start), pulse: pulse)",
           "return TimelineScrub(phase: .held(moment.interval.start), pulse: Pulse(count: pulse.count + 1, feedback: moment.feedback))", mode="stmt"),
    Mutant("clearresetspulse", S, "return TimelineScrub(phase: .idle, pulse: pulse)", "return TimelineScrub()", mode="stmt"),
    Mutant("stepfromsecond", S, "span.start - width", "span.start"),
    Mutant("stepbackfromlast", S, "span.end", "span.end - width"),
    Mutant("stepzero", S, "steps != 0", "true"),
    Mutant("stepreversed", S, "start + Double(steps) * width", "start - Double(steps) * width"),
    # A weather condition's line: which readings count.
    Mutant("conditionanysource", C, "reading.source == source", "true"),
    Mutant("conditiontemperatureundamaged", C, "ConditionTimeline.countedTemperatures.contains(temperature.converted(to: .celsius).value)", "true"),
    Mutant("conditionboundsinunit", C, "temperature.converted(to: .celsius).value", "temperature.value"),
    Mutant("conditionunconverted", C, "temperature.converted(to: unit.dimension).value", "temperature.value"),
    Mutant("conditionhumidityundamaged", C, "ConditionTimeline.countedHumidities.contains($0) ? $0 : nil", "$0"),
    Mutant("temperaturefloor", C, "-100 ... 100", "-99.9 ... 100"),
    # The mutant before this one leaves the range once, in its original branch.
    Mutant("temperatureceiling", C, "-100 ... 100", "-100 ... 99.9"),
    # The humidities' `0 ... 100` comes after the end of the temperatures' `-100 ... 100`, which the
    # two mutants before leave once, in their original branch.
    Mutant("humidityfloor", C, "0 ... 100", "0.1 ... 100", nth=1),
    # The mutant before this one leaves it once, in its original branch.
    Mutant("humidityceiling", C, "0 ... 100", "0 ... 99.9", nth=1),
    # Its buckets and points.
    # The second `Self.spacing`, after the one an empty timeline takes.
    Mutant("conditionshortest", C, "Self.spacing", "60", nth=1),
    Mutant("conditionemptywidth", C, "            bucketWidth = Self.spacing", "            bucketWidth = 60", mode="stmt"),
    Mutant("conditionbucketrounded", C, "(sample.time.timeIntervalSinceReferenceDate / width).rounded(.down)", "(sample.time.timeIntervalSinceReferenceDate / width).rounded()"),
    Mutant("conditionpointatend", C, "Date(timeIntervalSinceReferenceDate: bucket * width)", "Date(timeIntervalSinceReferenceDate: (bucket + 1) * width)"),
    Mutant("conditionunsorted", C, "totals.keys.sorted()", "Array(totals.keys)"),
    Mutant("conditionmeanfirst", C, "values.reduce(0, +) / Double(values.count)", "values[0]"),
    Mutant("conditionrangefromhighest", C, "lowest ... highest", "highest ... highest"),
    Mutant("conditionrangetolowest", C, "lowest ... highest", "lowest ... lowest"),
    # The conditions in the moments.
    Mutant("conditionwidthignored", M, "conditions.filter { !$0.segments.isEmpty }.map(\\.bucketWidth)", "[TimeInterval]()"),
    # The mutant before this one leaves the filter once, in its original branch.
    Mutant("conditionwidthfromempty", M, "conditions.filter { !$0.segments.isEmpty }", "conditions"),
    # The lines in order: those the span is read from, then those the gap edges are.
    Mutant("conditiontimesignored", M, "series.map(\\.line) + conditionSeries.map(\\.line)", "series.map(\\.line)", nth=0),
    Mutant("conditionedgesignored", M, "series.map(\\.line) + conditionSeries.map(\\.line)", "series.map(\\.line)", nth=1),
    # The pressure's mean in the moment comes first, then the condition's.
    Mutant("conditionsnotread", M, "series.line.mean(in: interval)", "Mean<Double>?.none", nth=1),
    # The start a migraine added at a moment takes.
    Mutant("backdatealwaysstart", B, "moment.duration <= Self.longestMomentByItsStart", "true"),
    Mutant("backdatealwaysmiddle", B, "moment.duration <= Self.longestMomentByItsStart", "false"),
    Mutant("backdatehourexclusive", B, "moment.duration <= Self.longestMomentByItsStart", "moment.duration < Self.longestMomentByItsStart"),
    Mutant("backdateatend", B, "moment.start + moment.duration / 2", "moment.start + moment.duration"),
    Mutant("backdateunrounded", B, "self.init(range: min(earliest, now) ... now, start: suggested.minuteStart)",
           "self.init(range: min(earliest, now) ... now, start: suggested)", mode="stmt"),
    Mutant("backdateroundsup", B, "(timeIntervalSinceReferenceDate / 60).rounded(.down)", "(timeIntervalSinceReferenceDate / 60).rounded(.up)"),
    Mutant("backdateroundsnearest", B, "(timeIntervalSinceReferenceDate / 60).rounded(.down)", "(timeIntervalSinceReferenceDate / 60).rounded()"),
    # The unmutated branch of backdateunrounded's schema, which holds the range a second time.
    Mutant("backdateearliestunheld", B, "min(earliest, now) ... now", "min(earliest, now).addingTimeInterval(-60) ... now", nth=1),
    Mutant("backdatefuture", B, "min(max(self, range.lowerBound), range.upperBound)", "max(self, range.lowerBound)"),
    Mutant("backdatebeforeperiod", B, "min(max(self, range.lowerBound), range.upperBound)", "min(self, range.upperBound)"),
    Mutant("backdatemoveignored", B, "BackdatedStart(range: range, start: date)", "self"),
    # The nearness, declared before the longest moment taken by its start.
    Mutant("backdatehournear", B, "60 * 60", "30 * 60", nth=0),
    Mutant("backdatelongesthalfhour", B, "60 * 60", "30 * 60", nth=1),
    Mutant("backdatenearexclusive", B, "abs(migraine.timeIntervalSince(start)) <= Self.nearness", "abs(migraine.timeIntervalSince(start)) < Self.nearness"),
    Mutant("backdatenearafteronly", B, "abs(migraine.timeIntervalSince(start)) <= Self.nearness", "migraine.timeIntervalSince(start) <= Self.nearness"),
    Mutant("backdatefarthest", B, "firstDistance < secondDistance", "firstDistance > secondDistance"),
    Mutant("backdatetielater", B, "first < second", "first > second"),
    Mutant("airqualityindexaspm25", C, "reading.airQuality?.usAirQualityIndex", "reading.airQuality?.pm25"),
    Mutant("implausibleindexcounted", C, "ConditionTimeline.countedAirQualityIndices.contains($0) ? $0 : nil", "$0"),
    Mutant("indexceiling", C, "0 ... 1_000", "0 ... 1_001"),
    Mutant("indexfloor", C, "0 ... 1_000", "-1 ... 1_000"),
    # An hour's estimate passed over once a reading supersedes it (MT-68).
    Mutant("supersedednotremoved", T, "entries.removingSuperseded()", "Array(entries)"),
    Mutant("conditionsupersedednotremoved", C, "entries.removingSuperseded()", "Array(entries)"),
    # The forecast's line where the weather's stops, and its moments (MT-69).
    Mutant("forecastoverlapsweather", F, "$0.time.addingTimeInterval(weather.bucketWidth)", "$0.time"),
    Mutant("forecastskipsbucket", F, "$0.time.addingTimeInterval(weather.bucketWidth)", "$0.time.addingTimeInterval(2 * weather.bucketWidth)"),
    Mutant("forecaststartexclusive", F, "start <= $0.timestamp", "start < $0.timestamp"),
    Mutant("forecastendinclusive", F, "$0.timestamp < end", "$0.timestamp <= end"),
    Mutant("forecastnoweathernothing", F, "Date.distantPast", "end"),
    Mutant("forecastfromfirstsegment", F, "weather.segments.last", "weather.segments.first"),
    # Not from the bucket holding now or before it (MT-69's review).
    Mutant("forecastignoresnow", F, "max(afterWeather, afterNow)", "afterWeather"),
    Mutant("forecastignoresweather", F, "max(afterWeather, afterNow)", "afterNow"),
    Mutant("forecasttakesnowsbucket", F, "(nowBucket + 1) * width", "nowBucket * width"),
    Mutant("forecastnowroundedup", F, "(now.timeIntervalSinceReferenceDate / width).rounded(.down)", "(now.timeIntervalSinceReferenceDate / width).rounded(.up)"),
    Mutant("forecastchangefromnothing", M, "self.series.first { $0.source == .weather }", "Series?.none"),
    # Not planted: `source == .forecast` as `true` (every series falling back on the weather's
    # pressure three hours before). The weather's own line continues itself, and the barometer's
    # change needs the same device family at both ends, which a weather point never has, so the
    # fallback never changes a barometer change: equivalent.
    Mutant("forecastchangeunconverted", M, "Measurement(value: mean.value, unit: weather.unit).converted(to: unit)", "Measurement(value: mean.value, unit: unit)"),
    Mutant("forecastmomentwithoutpressure", O, "$0.source == .forecast && $0.pressure != nil", "$0.source == .forecast"),
    Mutant("anymomentforecast", O, "$0.source == .forecast && $0.pressure != nil", "$0.pressure != nil"),
    # A condition's forecast line where the weather's stops, and its moments (MT-100).
    Mutant("conditionpublicasforecast", C, ".weather", "PressureSource.forecast"),
    Mutant("conditionsourceunset", C, "        self.source = source", "        self.source = .weather", mode="stmt"),
    Mutant("conditionforecastoverlapsweather", G, "$0.time.addingTimeInterval(weather.bucketWidth)", "$0.time"),
    Mutant("conditionforecastskipsbucket", G, "$0.time.addingTimeInterval(weather.bucketWidth)", "$0.time.addingTimeInterval(2 * weather.bucketWidth)"),
    Mutant("conditionforecaststartexclusive", G, "start <= $0.timestamp", "start < $0.timestamp"),
    Mutant("conditionforecastendinclusive", G, "$0.timestamp < end", "$0.timestamp <= end"),
    Mutant("conditionforecastnoweathernothing", G, "Date.distantPast", "end"),
    Mutant("conditionforecastfromfirstsegment", G, "weather.segments.last", "weather.segments.first"),
    Mutant("conditionforecastignoresnow", G, "max(afterWeather, afterNow)", "afterWeather"),
    Mutant("conditionforecastignoresweather", G, "max(afterWeather, afterNow)", "afterNow"),
    Mutant("conditionforecasttakesnowsbucket", G, "(nowBucket + 1) * width", "nowBucket * width"),
    Mutant("conditionforecastnowroundedup", G, "(now.timeIntervalSinceReferenceDate / width).rounded(.down)",
           "(now.timeIntervalSinceReferenceDate / width).rounded(.up)"),
    Mutant("conditionforecastasweather", G, ".forecast", "PressureSource.weather"),
    Mutant("conditionforecastothercondition", G, "weather.condition", "ConditionTimeline.Condition.relativeHumidity"),
    # The pressure's series comes first, then the condition's.
    Mutant("conditionmomentsourcelost", M, "series.source", "PressureSource.weather", nth=1),
    Mutant("conditionseriessourcelost", M, "timeline.source", "PressureSource.weather", nth=1),
    # The whole clause first, then the two inside it, each still there once in the original branch.
    Mutant("conditionforecastmomentignored", O, "conditions.contains { $0.source == .forecast && $0.value != nil }", "false"),
    Mutant("anyconditionmomentforecast", O, "$0.source == .forecast && $0.value != nil", "$0.value != nil"),
    Mutant("conditionforecastmomentwithoutvalue", O, "$0.source == .forecast && $0.value != nil", "$0.source == .forecast"),
    # How the barometer departs from the weather: the limits.
    Mutant("departuresmaller", D, "3.0", "2.9"),
    Mutant("departurelarger", D, "3.0", "3.1"),
    Mutant("departurenoshare", D, "smallestDeparture + shareOfOffset * abs(offset)", "smallestDeparture"),
    Mutant("departuresignedshare", D, "shareOfOffset * abs(offset)", "shareOfOffset * offset"),
    Mutant("departurelimitopen", D, "abs(departure) < limit", "abs(departure) <= limit"),
    Mutant("departurelongerpause", D, "6 * hour", "7 * hour"),
    Mutant("departurepauseopen", D, "time.timeIntervalSince(earlier.time) <= BarometerDepartures.longestPause",
           "time.timeIntervalSince(earlier.time) < BarometerDepartures.longestPause"),
    Mutant("departurefewerhours", D, "end - first >= fewestHours", "end - first >= fewestHours - 1"),
    Mutant("departuremorehours", D, "end - first >= fewestHours", "end - first > fewestHours", nth=1),
    Mutant("departurewholestretch", D, "84 * hour", "8_400 * hour"),
    Mutant("departureshorterreach", D, "84 * hour", "83 * hour", nth=0),
    Mutant("departureanyweather", D, "place.distance(to: weather) <= BarometerDepartures.weatherReach", "true"),
    Mutant("departureweatherhere", D, "UnitLength.kilometers", "UnitLength.meters"),
    # The offset, and the way an hour departs.
    Mutant("departureuncentred", D, "hour.difference - offset", "hour.difference"),
    Mutant("departuremean", D, "compared[first ..< end].map(\\.difference).median",
           "compared[first ..< end].map(\\.difference).mean"),
    Mutant("departuremedianlower", D, "(sorted[(count - 1) / 2] + sorted[count / 2]) / 2", "sorted[(count - 1) / 2]"),
    Mutant("departureunsorted", D, "sorted()", "self"),
    Mutant("departureanyside", D, "side == earlier.side", "(side == 0) == (earlier.side == 0)"),
    # How many in a row, each of the whole condition, so its text stays whole for the next.
    Mutant("departuretwohours", D, "run.count >= lastingHours && run[0].side != 0", "run.count >= 2 && run[0].side != 0"),
    Mutant("departurefourhours", D, "run.count >= lastingHours && run[0].side != 0", "run.count >= 4 && run[0].side != 0"),
    Mutant("departuresteadylasts", D, "run.count >= lastingHours && run[0].side != 0", "run.count >= 3"),
    Mutant("departurestartalone", D, "(start + end) / 2", "start"),
    Mutant("departurenextneeded", D, "pressures[point.time + BarometerDepartures.hour] ?? start", "pressures[point.time + BarometerDepartures.hour] ?? 0"),
    # The stretches: the places either side of an adjacent hour first, then those either side of a gap.
    Mutant("departurefamiliesmixed", D, "Dictionary(grouping: segments, by: \\.deviceFamily)", "Dictionary(grouping: segments) { _ in DeviceFamily?.none }"),
    Mutant("departureplacesjoin", D, "Coordinate.areSamePlace(earlier.place, place)", "true", nth=0),
    Mutant("departuregapsplits", D, "earlier.place != nil && place != nil && Coordinate.areSamePlace(earlier.place, place)", "false"),
    Mutant("departuregapjoins", D, "earlier.place != nil && place != nil && Coordinate.areSamePlace(earlier.place, place)",
           "Coordinate.areSamePlace(earlier.place, place)"),
    Mutant("departurestretchlost", D, "Self.hours(of: points.compactMap { weather.compared(with: $0) }, stretch: index)",
           "Self.hours(of: points.compactMap { weather.compared(with: $0) }, stretch: 0)"),
    # The averages.
    Mutant("averagesanyhour", D, "hours.contains(where: \\.isLasting) && abs(departure) >= hours.map(\\.limit).mean",
           "abs(departure) >= hours.map(\\.limit).mean"),
    Mutant("averagesanysize", D, "hours.contains(where: \\.isLasting) && abs(departure) >= hours.map(\\.limit).mean",
           "hours.contains { $0.isLasting }"),
    Mutant("averagesoneway", D, "hours.contains(where: \\.isLasting) && abs(departure) >= hours.map(\\.limit).mean",
           "hours.contains { $0.isLasting } && departure >= hours.map(\\.limit).mean"),
    Mutant("averagesnewestfirst", D, "$0.key > $1.key", "$0.key < $1.key"),
]
