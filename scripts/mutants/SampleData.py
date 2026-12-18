# Planted bugs for SampleData; run with `just mutate SampleData`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/SampleData/<file>
# (or `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression.
# Every mutant must be caught; one that survives needs a test, or a note here saying why it is
# equivalent to the original.
#
# Known equivalent mutants (they survive by design): none planted.
#
# Not planted: `sinceDrop < 0` as `<= 0`. At the boundary both branches give the same level, 0, so
# no week can tell them apart.
#
# Not planted: two series or two migraines drawing from one seed node (`seeds["barometer", minute]`
# as `seeds["weather", minute]`, every migraine from "before"). The values stay in their ranges and
# differ between seeds; only their correlation changes, which nothing reading the week relies on.
#
# Not planted: each reading's source. `.weather` and `.barometer` are arguments after a label, which
# no expression mutant can wrap alone, and `.barometer` is also part of `Self.barometerMinutes`.
# SampleWeekTests pins both lists' sources. Nor the weather readings' empty conditions, an argument
# after a label too; SampleWeekTests pins them.
#
# SampleData.pins.json beside this file names the tests that caught each mutant; `just mutate`
# writes it, and it is committed. LIMIT, when set, is how many seconds a bundle may run under a
# mutant before it counts as caught (120 by default).

TESTS = ["SampleDataTests"]

W = "SampleWeek.swift"

MUTANTS = [
    # The week's shape. A declaration can't hold a statement mutant, so constants are mutated as
    # their literals, or where they are used.
    Mutant("hourshort", W, "0 ..< Self.hours", "0 ..< Self.hours - 1"),
    Mutant("barometershort", W, "0 ..< Self.barometerMinutes", "0 ..< Self.barometerMinutes - 1"),
    Mutant("baselinehigh", W, "1_015.0", "1_016.0"),
    # The doc comment's "0.8 hPa" comes first.
    Mutant("tideflat", W, "0.8", "0.4", nth=1),
    Mutant("tidedaily", W, "2 * .pi * hour / 12", "2 * .pi * hour / 24"),
    Mutant("dropearly", W, "Double(hours - 1) - dropHours", "Double(hours - 13) - dropHours"),
    # The drop's 12.0 comes before the altitude's.
    Mutant("dropslow", W, "12.0", "24.0", nth=0),
    Mutant("sealevelbarometer", W, "12.0", "0.0", nth=1),
    Mutant("dropshallow", W, "10.0", "7.0"),
    Mutant("frontbeforedrop", W, "return 0", "return -dropDepth", mode="stmt"),
    Mutant("dropupward", W, "return -dropDepth * sinceDrop / dropHours", "return dropDepth * sinceDrop / dropHours", mode="stmt"),
    Mutant("dropstopsatnewesthour", W, "return -dropDepth * sinceDrop / dropHours",
           "return -dropDepth * min(sinceDrop, dropHours) / dropHours", mode="stmt"),
    Mutant("barometeraboveweather", W, "Self.level(atHour: hour) - Self.altitudeOffset", "Self.level(atHour: hour) + Self.altitudeOffset"),
    Mutant("weathernoisy", W, "-0.25 ..< 0.25", "-0.5 ..< 0.5"),
    Mutant("barometernoisy", W, "-0.05 ..< 0.05", "-0.5 ..< 0.5"),
    Mutant("weathernoiseshared", W, 'seeds["weather", hour]', 'seeds["weather", 0]'),
    Mutant("barometernoiseshared", W, 'seeds["barometer", minute]', 'seeds["barometer", 0]'),
    Mutant("weatheranhourlate", W, "Self.level(atHour: Double(hour))", "Self.level(atHour: Double(hour) + 1)"),

    # When each reading and migraine falls.
    Mutant("weekendsanhourlate", W, "Double(Self.hours - 1) * Self.secondsPerHour", "Double(Self.hours) * Self.secondsPerHour"),
    Mutant("hourroundednearest", W, "(date.timeIntervalSince1970 / secondsPerHour).rounded(.down)",
           "(date.timeIntervalSince1970 / secondsPerHour).rounded()"),
    Mutant("minuteroundednearest", W, "(date.timeIntervalSince1970 / secondsPerMinute).rounded(.down)",
           "(date.timeIntervalSince1970 / secondsPerMinute).rounded()"),
    Mutant("barometerendsaminutelate", W, "Self.barometerMinutes - 1 - minute", "Self.barometerMinutes - minute"),
    Mutant("minutelong", W, "60.0", "61.0"),
    Mutant("hourlong", W, "3_600.0", "3_660.0"),
    Mutant("barometerhourinminutes", W, "timestamp.timeIntervalSince(start) / Self.secondsPerHour",
           "timestamp.timeIntervalSince(start) / Self.secondsPerMinute"),
    Mutant("dropatweekstart", W, "start.addingTimeInterval(Self.dropStartHour * Self.secondsPerHour)", "start"),
    Mutant("dropspansaday", W, "Self.dropHours * Self.secondsPerHour", "2 * Self.dropHours * Self.secondsPerHour"),
    Mutant("migrainebeforedropearly", W, "6 * 60 ..< 66 * 60", "0 ..< 6 * 60"),
    Mutant("migrainemidweeklate", W, "80 * 60 ..< 130 * 60", "131 * 60 ..< 150 * 60"),
    Mutant("migraineafterdrop", W, "152 * 60 ..< 158 * 60", "158 * 60 ..< 164 * 60"),
    Mutant("migraineinhours", W, 'Double(seeds["migraine", name].integer(in: minutes)) * Self.secondsPerMinute',
           'Double(seeds["migraine", name].integer(in: minutes)) * Self.secondsPerHour'),
    Mutant("readingsbarometerfirst", W, "weather + barometer", "barometer + weather"),
    Mutant("weatherwithoutairquality", W, "AirQuality()", "nil"),
]
