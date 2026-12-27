# Planted bugs for IntentSupport; run with `just mutate IntentSupport`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/IntentSupport/<file>
# (or `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression. Every
# mutant must be caught; one that survives needs a test, or a note here saying why it is equivalent to
# the original.
#
# Known equivalent mutants (they survive by design): none planted.
#
# IntentSupport.pins.json beside this file names the tests that caught each mutant; `just mutate` writes
# it, and it is committed. LIMIT, when set, is how many seconds a bundle may run under a mutant before
# it counts as caught (120 by default).

TESTS = ["IntentSupportTests"]

T = "SpokenTime.swift"
P = "SpokenPressure.swift"
A = "WeatherAge.swift"
G = "IntentGate.swift"

MUTANTS = [
    # The time a past moment is told by.
    Mutant("todayneverso", T, "calendar.isDate(date, inSameDayAs: now)", "false"),
    Mutant("yesterdayneverso", T, "calendar.isDate(date, inSameDayAs: yesterday)", "false"),
    Mutant("yearalwayssaid", T, "isThisYear ? day : day.year()", "day.year()"),
    Mutant("yearneversaid", T, "isThisYear ? day : day.year()", "day"),
    # The pressure, its trend and its change.
    Mutant("directionflipped", P, 'rounded < 0 ? "down" : "up"', 'rounded < 0 ? "up" : "down"'),
    Mutant("nochangenever", P, "rounded == 0", "false"),
    Mutant("sizesigned", P, "abs(rounded.value)", "rounded.value"),
    Mutant("waswhilenew", P, 'age == nil ? "is" : "was"', '"was"'),
    Mutant("iswhileold", P, 'age == nil ? "is" : "was"', '"is"'),
    Mutant("ageunsaid", P, "[age, answer].compactMap(\\.self)", "[answer]"),
    # How old the weather is.
    Mutant("staleatthree", A, "now.timeIntervalSince(timestamp) > staleAge", "now.timeIntervalSince(timestamp) >= staleAge"),
    Mutant("neverstale", A, "now.timeIntervalSince(timestamp) > staleAge", "false"),
    Mutant("daysfromdayone", A, "hours < 48", "hours < 24"),
    Mutant("daysatfortynine", A, "hours < 48", "hours <= 48"),
    # The gate.
    Mutant("gateneveropens", G, "isOpen.send(true)", None, mode="stmt"),
    Mutant("gatealwaysopen", G, "CurrentValueSubject(false)", "CurrentValueSubject(true)"),
    Mutant("gatenotshared", G, "Factory(scope: .cached) { IntentGate() }", "Factory { IntentGate() }"),
]
