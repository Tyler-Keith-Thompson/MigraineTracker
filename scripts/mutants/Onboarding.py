# Planted bugs for Onboarding; run with `just mutate Onboarding`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/Onboarding/<file>
# (or `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression.
# Every mutant must be caught; one that survives needs a test, or a note here saying why it is
# equivalent to the original.
#
# Known equivalent mutants (they survive by design): none planted.
#
# Not planted: renaming a page's identifier (`case mainKind` to `case mainKind = "mainPainKind"`). A
# case declaration isn't an expression or a statement, so the schemata build can't switch it; the
# identifiers are pinned by OnboardingRecordTests' test of the identifiers kept.
#
# Onboarding.pins.json beside this file names the tests that caught each mutant; `just mutate`
# writes it, and it is committed. LIMIT, when set, is how many seconds a bundle may run under a
# mutant before it counts as caught (120 by default).

TESTS = ["OnboardingTests"]

R = "OnboardingRecord.swift"
P = "OnboardingPage.swift"

MUTANTS = [
    # The migration from the finished/skipped mark.
    Mutant("migrationignored", R, "defaults.bool(forKey: Self.finishedKey) ? OnboardingPage.firstOnboarding.map(\\.rawValue) : []", "[]"),
    Mutant("migrationseeseverything", R, "OnboardingPage.firstOnboarding.map(\\.rawValue)", "OnboardingPage.allCases.map(\\.rawValue)"),
    Mutant("migrationinverted", R, "defaults.bool(forKey: Self.finishedKey)", "!defaults.bool(forKey: Self.finishedKey)"),
    Mutant("oldmarkoverkept", R, "defaults.stringArray(forKey: Self.key)", "(defaults.bool(forKey: Self.finishedKey) ? nil : defaults.stringArray(forKey: Self.key))"),
    Mutant("finishedkeyrenamed", R, "\"onboardingFinished\"", "\"onboardingDone\""),
    # Marking pages seen.
    Mutant("marknotkept", R, "defaults.set(kept.sorted(), forKey: Self.key)", "", mode="stmt"),
    Mutant("markforgetsearlier", R, "Set(identifiers).union(pages.map(\\.rawValue))", "Set(pages.map(\\.rawValue))"),
    Mutant("markunsorted", R, "kept.sorted()", "Array(kept)"),
    Mutant("keyrenamed", R, "\"onboardingPagesSeen\"", "\"onboardingSeen\""),
    Mutant("unknowndropped", R, "Set(identifiers)", "Set(identifiers.filter { OnboardingPage(rawValue: $0) != nil })"),
    Mutant("notstandarddefaults", R, "UserDefaults.standard", "UserDefaults()"),
    # The pages and the delta.
    Mutant("firstonboardinglacksmotion", P, "[.weather, .pressure, .headfront, .motion, .location, .sharing]", "[.weather, .pressure, .headfront, .location, .sharing]"),
    Mutant("firstonboardingholdsnotifications", P, "[.weather, .pressure, .headfront, .motion, .location, .sharing]", "[.weather, .pressure, .headfront, .motion, .location, .sharing, .notifications]"),
    Mutant("unseeninverted", P, "allCases.filter { !seen.contains($0) }", "allCases.filter { seen.contains($0) }"),
    Mutant("unseenignoresseen", P, "allCases.filter { !seen.contains($0) }", "allCases"),
    Mutant("unseenreversed", P, "allCases.filter { !seen.contains($0) }", "Array(allCases.filter { !seen.contains($0) }.reversed())"),
]
