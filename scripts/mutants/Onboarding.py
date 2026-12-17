# Planted bugs for Onboarding; run with `just mutate Onboarding`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/Onboarding/<file>
# (or `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression.
# Every mutant must be caught; one that survives needs a test, or a note here saying why it is
# equivalent to the original.
#
# Known equivalent mutants (they survive by design): none planted.
#
# Onboarding.pins.json beside this file names the tests that caught each mutant; `just mutate`
# writes it, and it is committed. LIMIT, when set, is how many seconds a bundle may run under a
# mutant before it counts as caught (120 by default).

TESTS = ["OnboardingTests"]

R = "OnboardingRecord.swift"

MUTANTS = [
    Mutant("neverfinished", R, "defaults.bool(forKey: Self.key)", "false"),
    Mutant("alwaysfinished", R, "defaults.bool(forKey: Self.key)", "true"),
    Mutant("marknotkept", R, "defaults.set(true, forKey: Self.key)", "", mode="stmt"),
    Mutant("markkeptfalse", R, "defaults.set(true, forKey: Self.key)", "defaults.set(false, forKey: Self.key)", mode="stmt"),
    Mutant("keyrenamed", R, "\"onboardingFinished\"", "\"onboardingSeen\""),
    Mutant("notstandarddefaults", R, "UserDefaults.standard", "UserDefaults()"),
]
