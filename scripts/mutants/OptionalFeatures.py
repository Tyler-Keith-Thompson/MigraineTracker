# Planted bugs for OptionalFeatures; run with `just mutate OptionalFeatures`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/OptionalFeatures/<file>
# (or `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression.
# Every mutant must be caught; one that survives needs a test, or a note here saying why it is
# equivalent to the original.
#
# Known equivalent mutants (they survive by design): none planted.
#
# Not planted: `UserDefaults.standard` swapped for other defaults. The tests keep their picks in
# suites of their own and never write to the standard defaults, so none reads that factory.
#
# Not planted: renaming the feature (`case allWeatherChart` given another raw value). A case
# declaration isn't an expression or a statement, so the schemata build can't switch it; the raw
# value is pinned by OptionalFeatureTests' test of the identifiers.
#
# OptionalFeatures.pins.json beside this file names the tests that caught each mutant; `just mutate`
# writes it, and it is committed. LIMIT, when set, is how many seconds a bundle may run under a
# mutant before it counts as caught (120 by default).

TESTS = ["OptionalFeaturesTests"]

P = "OptionalFeaturePreference.swift"
F = "OptionalFeature.swift"

MUTANTS = [
    # Reading the picks.
    Mutant("readsnothing", P, "Set(OptionalFeature.allCases.filter { defaults.bool(forKey: $0.key) })", "[]"),
    Mutant("readseverything", P, "Set(OptionalFeature.allCases.filter { defaults.bool(forKey: $0.key) })", "Set(OptionalFeature.allCases)"),
    Mutant("readinverted", P, "defaults.bool(forKey: $0.key)", "!defaults.bool(forKey: $0.key)"),
    Mutant("keyrenamed", P, "\"optionalFeature.\\(rawValue)\"", "\"feature.\\(rawValue)\""),
    Mutant("keyshared", P, "\"optionalFeature.\\(rawValue)\"", "\"optionalFeature.sinceRemoved\""),
    # Keeping them and telling the readers.
    Mutant("onnotkept", P, "defaults.set(true, forKey: feature.key)", "", mode="stmt"),
    Mutant("offnotkept", P, "defaults.set(false, forKey: feature.key)", "", mode="stmt"),
    Mutant("onnottold", P, "changes.send(turnedOn)", "", mode="stmt", nth=0),
    Mutant("offnottold", P, "changes.send(turnedOn)", "", mode="stmt", nth=1),
    # The words.
    Mutant("standinginverted", F, "isOn ? \"On. History opens on it.\" : \"Off. History shows one chart at a time.\"", "isOn ? \"Off. History shows one chart at a time.\" : \"On. History opens on it.\""),
]
