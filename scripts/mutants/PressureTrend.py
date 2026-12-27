# Planted bugs for PressureTrend; run with `just mutate PressureTrend`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/PressureTrend/<file>
# (or `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression.
# Every mutant must be caught; one that survives needs a test, or a note here saying why it is
# equivalent to the original.
#
# Known equivalent mutants (they survive by design): none planted.
#
# PressureTrend.pins.json beside this file names the tests that caught each mutant; `just mutate`
# writes it, and it is committed. LIMIT, when set, is how many seconds a bundle may run under a
# mutant before it counts as caught (120 by default).

TESTS = ["PressureTrendTests"]

P = "PressureTendency.swift"
M = "Moment.swift"
T = "Trend.swift"
O = "PressureOutlook.swift"
S = "Trend+Symbol.swift"

CLOSEST = "($0.distance(to: target), $0.timestamp) < ($1.distance(to: target), $1.timestamp)"
MEDIAN = "readings.map(\\.hectopascals).sorted().median"

MUTANTS = [
    # Each mutant writes its `old` and `new` into the file, so the ones after it count occurrences
    # in the mutated text; the comment on each `nth` says which occurrence it picks.
    # How new the newest reading must be.
    Mutant("stalestrict", P, "latest.timestamp >= now.addingTimeInterval(-Self.tolerance)", "latest.timestamp > now.addingTimeInterval(-Self.tolerance)"),
    # The original bound, after the one inside the mutant above.
    Mutant("staleallowed", P, "now.addingTimeInterval(-Self.tolerance)", "Date.distantPast", nth=1),
    Mutant("oldestaslatest", P, "moments.max(by: { $0.timestamp < $1.timestamp })", "moments.min(by: { $0.timestamp < $1.timestamp })"),
    # The tolerance and the windows.
    Mutant("toleranceshrunk", P, "30 * 60", "29 * 60"),
    Mutant("tolerancewidened", P, "30 * 60", "31 * 60"),
    Mutant("threehourwindow", P, "3 * 60 * 60", "2 * 60 * 60"),
    Mutant("daywindow", P, "24 * 60 * 60", "23 * 60 * 60"),
    Mutant("trendfromday", P, "threeHourChange?.value", "twentyFourHourChange?.value"),
    # The reading closest to the time asked for.
    Mutant("anyreadingnear", P, "$0.distance(to: target) <= PressureTendency.tolerance", "true"),
    Mutant("nearstrict", P, "$0.distance(to: target) <= PressureTendency.tolerance", "$0.distance(to: target) < PressureTendency.tolerance"),
    Mutant("tielater", P, CLOSEST, "($0.distance(to: target), $1.timestamp) < ($1.distance(to: target), $0.timestamp)"),
    Mutant("farthest", P, CLOSEST, "($0.distance(to: target), $0.timestamp) > ($1.distance(to: target), $1.timestamp)"),
    Mutant("signflipped", P, "latest.hectopascals - $0.hectopascals", "$0.hectopascals - latest.hectopascals"),
    # A moment's pressure.
    Mutant("distancesigned", M, "abs(timestamp.timeIntervalSince(date))", "timestamp.timeIntervalSince(date)"),
    Mutant("notconverted", M, "pressure.converted(to: .hectopascals).value", "pressure.value"),
    Mutant("mean", M, MEDIAN, "readings.map(\\.hectopascals).reduce(0, +) / Double(readings.count)"),
    Mutant("unsortedmedian", M, MEDIAN, "readings.map(\\.hectopascals).median"),
    Mutant("evenupper", M, "(self[middle - 1] + self[middle]) / 2", "self[middle]"),
    Mutant("evenlower", M, "(self[middle - 1] + self[middle]) / 2", "self[middle - 1]"),
    # The trend's bands.
    Mutant("fastboundaryexcluded", T, "(-Self.fastFall.value)", "((-Self.fastFall.value).nextDown)"),
    Mutant("fastmovedin", T, "2.0", "1.5"),
    Mutant("fallingboundaryexcluded", T, "(-Self.smallestMove.value)", "((-Self.smallestMove.value).nextDown)"),
    # The rising band's, after the two inside the mutant above.
    Mutant("risingboundaryexcluded", T, "Self.smallestMove.value", "Self.smallestMove.value.nextUp", nth=2),
    Mutant("fastisfalling", T, ".fallingFast", ".falling"),
    Mutant("risingissteady", T, ".rising", ".steady"),
    Mutant("steadyisrising", T, "self = .steady", "self = .rising", mode="stmt"),
    Mutant("unknownissteady", T, "self = .unknown", "self = .steady", mode="stmt"),
    # The arrows and the words every screen and face draws the trend with.
    Mutant("fastlooksfalling", S, '"arrow.down"', '"arrow.down.right"'),
    Mutant("steadylooksrising", S, '"arrow.right"', '"arrow.up.right"'),
    Mutant("fastcharacterslants", S, r'"\u{2193}"', r'"\u{2198}\u{FE0E}"'),
    Mutant("risingcharacterisemoji", S, r'"\u{2197}\u{FE0E}"', r'"\u{2197}"'),
    Mutant("fastreadsfalling", S, '"Pressure falling fast"', '"Pressure falling"'),
    # An hour's estimate passed over once a reading supersedes it (MT-68).
    Mutant("supersedednotremoved", M, "readings.removingSuperseded()", "Array(readings)"),
    # The forecast's day ahead (MT-69): which readings count. The hour first, while "60 * 60"
    # occurs only in the window's and its own (nth=1).
    Mutant("outlooklasthourlonger", O, "60 * 60", "2 * 60 * 60", nth=1),
    Mutant("outlookanysource", O, "forecast.filter { $0.source == .forecast }", "Array(forecast)"),
    Mutant("outlookcountslatest", O, "$0.timestamp > start", "$0.timestamp >= start"),
    # The day starts at the later of the reading and now (MT-69's review).
    Mutant("outlookfromreading", O, "max(latest.timestamp, now)", "latest.timestamp"),
    Mutant("outlookfromnow", O, "max(latest.timestamp, now)", "now"),
    Mutant("outlookfromearlier", O, "max(latest.timestamp, now)", "min(latest.timestamp, now)"),
    Mutant("outlookendexclusive", O, "$0.timestamp <= end", "$0.timestamp < end"),
    Mutant("outlookdayshorter", O, "24 * 60 * 60", "23 * 60 * 60"),
    Mutant("outlookdaylonger", O, "24 * 60 * 60", "25 * 60 * 60"),
    Mutant("outlookunconverted", O, "latest.pressure.converted(to: .hectopascals).value", "latest.pressure.value"),
    # The change: the furthest hour, the earlier of a tie, its size and direction.
    Mutant("outlooknearest", O, "abs($0.hectopascals - base) < abs($1.hectopascals - base)", "abs($0.hectopascals - base) > abs($1.hectopascals - base)"),
    Mutant("outlookrisesonly", O, "abs($0.hectopascals - base) < abs($1.hectopascals - base)", "$0.hectopascals - base < $1.hectopascals - base"),
    Mutant("outlooktielater", O, "abs($0.hectopascals - base) < abs($1.hectopascals - base)", "abs($0.hectopascals - base) <= abs($1.hectopascals - base)"),
    Mutant("outlooksignflipped", O, "change > 0 ? .rising(peak) : .falling(peak)", "change < 0 ? .rising(peak) : .falling(peak)"),
    # The size, after the guard's abs(change) (nth=1).
    Mutant("outlooksizesigned", O, "abs(change)", "change", nth=1),
    Mutant("outlooktimeoflatest", O, "furthest.timestamp", "start"),
    # Steady: the band and whether the forecast reaches the day's last hour.
    Mutant("outlookbandinclusive", O, "abs(change) < Self.steadyBand", "abs(change) <= Self.steadyBand"),
    Mutant("outlookbandnarrower", O, "2.0", "1.0"),
    Mutant("outlookbandwider", O, "2.0", "3.0"),
    Mutant("outlooksteadyunreached", O, "last.timestamp >= end.addingTimeInterval(-Self.hour)", "true"),
    Mutant("outlooksteadystrict", O, "last.timestamp >= end.addingTimeInterval(-Self.hour)", "last.timestamp > end.addingTimeInterval(-Self.hour)"),
    Mutant("outlookfirstaslast", O, "ahead.last", "ahead.first"),

]
