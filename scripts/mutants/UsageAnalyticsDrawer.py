# Planted bugs for UsageAnalyticsDrawer; run with `just mutate UsageAnalyticsDrawer`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/UsageAnalyticsDrawer/<file>
# (or `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression.
# Every mutant must be caught; one that survives needs a test, or a note here saying why it is
# equivalent to the original.
#
# Known equivalent mutants (they survive by design): none planted. Not planted: the hand-over to the
# drawer's log (AnalyticsEvents.record), which belongs to DebugDrawerAnalytics, where no test can
# read what it keeps.
#
# UsageAnalyticsDrawer.pins.json beside this file names the tests that caught each mutant; `just mutate`
# writes it, and it is committed. LIMIT, when set, is how many seconds a bundle may run under a
# mutant before it counts as caught (120 by default).

TESTS = ["UsageAnalyticsDrawerTests"]

W = "DebugDrawerDestination.swift"

MUTANTS = [
    # What the drawer shows.
    Mutant("noscreen", W, "properties[\"screen\"] = .string(screen)", "", mode="stmt"),
    Mutant("noproperties", W, "properties.merge(object.mapValues(AnalyticsValue.init(converting:))) { _, property in property }", "", mode="stmt"),
]
