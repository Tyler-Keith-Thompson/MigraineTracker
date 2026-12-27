# Planted bugs for RiskWords; run with `just mutate RiskWords`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/RiskWords/<file> (or
# `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression. Every mutant
# must be caught; one that survives needs a test, or a note here saying why it is equivalent to the
# original.
#
# Known equivalent mutants (they survive by design): none planted. Not planted: the default words of a
# feature missing from the table of changes, which holds every one, and the sentences themselves,
# which the tests write out whole.
#
# RiskWords.pins.json beside this file names the tests that caught each mutant; `just mutate` writes
# it, and it is committed. LIMIT, when set, is how many seconds a bundle may run under a mutant before
# it counts as caught (120 by default).

TESTS = ["RiskWordsTests"]

L = "MigraineRiskLabel.swift"
M = "MigraineMatchSentence.swift"

MUTANTS = [
    Mutant("levellost", L, "level = risk.level", "level = nil", mode="stmt"),
    Mutant("firstnever", L, "remaining == MigrainePredictor.migrainesNeeded", "false"),
    Mutant("lowlooksmoderate", L, '"checkmark.circle"', '"exclamationmark.circle"'),
    Mutant("nothingmatchedmatches", M, "matched > 0", "true"),
    Mutant("forecastalwaysnamed", M, "comparison.comparesForecast", "true", nth=0),
    Mutant("forecastalwaysopens", M, "comparison.comparesForecast", "true", nth=1),
    Mutant("driversalwayslisted", M, "!phrases.isEmpty", "true"),
    Mutant("firstdriverofany", M, "$0.feature == feature", "true"),
    Mutant("pressuredirection", M, 'hectopascals < 0 ? "falling" : "rising"', '"falling"'),
    Mutant("wordsdirection", M, 'change < 0 ? falling : change > 0 ? "rising" : "steady"', "falling"),
]
