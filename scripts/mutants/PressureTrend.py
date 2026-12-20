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
    Mutant("fastboundaryexcluded", T, "(-2.0)", "((-2.0).nextDown)"),
    # The original `(-2.0)`, after the one inside the mutant above.
    Mutant("fastmovedin", T, "(-2.0)", "(-1.5)", nth=1),
    Mutant("fallingboundaryexcluded", T, "(-1.0)", "((-1.0).nextDown)"),
    Mutant("risingboundaryexcluded", T, "(1.0)", "((1.0).nextUp)"),
    Mutant("fastisfalling", T, ".fallingFast", ".falling"),
    Mutant("risingissteady", T, ".rising", ".steady"),
    Mutant("steadyisrising", T, "self = .steady", "self = .rising", mode="stmt"),
    Mutant("unknownissteady", T, "self = .unknown", "self = .steady", mode="stmt"),
    # An hour's estimate passed over once a reading supersedes it (MT-68).
    Mutant("supersedednotremoved", M, "readings.removingSuperseded()", "Array(readings)"),
]
