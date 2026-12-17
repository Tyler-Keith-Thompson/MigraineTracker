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
    Mutant("nogaps", T, "previous.time.addingTimeInterval(width) == point.time", "true"),
    Mutant("alwaysgaps", T, "previous.time.addingTimeInterval(width) == point.time", "false"),
    # The range.
    Mutant("rangefromhighest", T, "lowest ... highest", "highest ... highest"),
    Mutant("rangetolowest", T, "lowest ... highest", "lowest ... lowest"),
]
