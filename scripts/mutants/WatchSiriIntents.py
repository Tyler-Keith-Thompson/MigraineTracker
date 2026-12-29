# Planted bugs for WatchSiriIntents; run with `just mutate WatchSiriIntents`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/WatchSiriIntents/<file>
# (or `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression. Every
# mutant must be caught; one that survives needs a test, or a note here saying why it is equivalent to
# the original.
#
# Known equivalent mutants (they survive by design): none planted. Not planted: the log line; the
# length of PainLogger.lookupLimit, as the test ends the wait at once rather than times it; the intents'
# titles, phrases and policies, which the compiler wants as literals and Apps/MigraineTrackerWatch's
# app_intents_test pins in the built app; and the question about a repeat as the intent asks it, which
# only the system can answer (PainLoggerTests ask it by a closure).
#
# WatchSiriIntents.pins.json beside this file names the tests that caught each mutant; `just mutate` writes
# it, and it is committed. LIMIT, when set, is how many seconds a bundle may run under a mutant before
# it counts as caught (120 by default).

TESTS = ["WatchSiriIntentsTests"]

L = "PainLogger.swift"
M = "LogMainPainIntent.swift"
P = "PressureAnswer.swift"
R = "RiskAnswer.swift"
K = "FixedPainKind.swift"

MUTANTS = [
    # Which kind is logged.
    Mutant("mainkindignored", L, "reports.newest().execute()?.mainKind ?? .migraine", ".migraine"),
    Mutant("unreadableisamigraine", L, "throw Failure.mainKindUnknown", "return .migraine", mode="stmt"),
    Mutant("jointpainlost", K, ".jointPain(nil)", ".backPain"),
    # The question about a repeat, from the record and from the log.
    Mutant("repeatunasked", L, "try await confirm(repeated.repeatQuestion(timeOfDay))", None, mode="stmt"),
    Mutant("repeatnotsaved", L, "_ = try await save(entry, unlessRepeated: false)", None, mode="stmt"),
    Mutant("recordignored", L, "[recentEntries.newestRepeat(of: entry.kind, at: entry.start), logged]", "[logged]"),
    Mutant("logignored", L, "[recentEntries.newestRepeat(of: entry.kind, at: entry.start), logged]",
           "[recentEntries.newestRepeat(of: entry.kind, at: entry.start)]"),
    Mutant("oldestrepeatnamed", L, "$0.start < $1.start", "$0.start > $1.start"),
    Mutant("notrecorded", L, "recentEntries.update(with: .logged(entry), at: wallClock.now)", None, mode="stmt"),
    # The save.
    Mutant("cancelledsaves", L, "!cancelled.isCompleted", "true"),
    Mutant("failureunsaid", L, "throw Failure.notSaved", "return .made", mode="stmt"),
    Mutant("queuenotshared", L, "Factory(scope: .cached) { SerialTaskQueue() }", "Factory { SerialTaskQueue() }"),
    # The answers.
    Mutant("changeunsaid", P, "report.threeHourChange", "Measurement<UnitPressure>?.none"),
    Mutant("pressureunreadableismissing", P, "return ReportWords.unreadable", "return ReportWords.missing", mode="stmt"),
    Mutant("riskunreadableismissing", R, "return ReportWords.unreadable", "return ReportWords.missing", mode="stmt"),
    Mutant("riskofamigraine", R, "risk.title(of: report.mainKind)", "risk.title(of: .migraine)"),
    Mutant("riskageunsaid", R, "WeatherAge.sentence(report.timestamp, now: wallClock.now)", "String?.none"),
    # The Smart Stack's button.
    Mutant("taplogsarepeat", L, "try await save(entry, unlessRepeated: true)", "try await save(entry, unlessRepeated: false)", nth=1),
    Mutant("taprepeatunshown", L, "recentEntries.update(with: .logged(repeated), at: wallClock.now)", None, mode="stmt"),
    Mutant("tapfailureunshown", L, "recentEntries.update(with: .failed(entry), at: wallClock.now)", None, mode="stmt"),
    Mutant("tapgatelimitshort", M, "Duration.seconds(10)", "Duration.milliseconds(9_999)"),
    Mutant("tapbeforerestored", M, "await keeper.waitUntilNewestKept()", None, mode="stmt", nth=0),
    Mutant("tapreturnsbeforekept", M, "await keeper.waitUntilNewestKept()", None, mode="stmt", nth=1),
    # Each intent waits at the gate.
    Mutant("logpaindoesnotwait", "LogPainIntent.swift", "try await gate.waitUntilOpen()", None, mode="stmt"),
    Mutant("riskdoesnotwait", "RiskIntent.swift", "try await gate.waitUntilOpen()", None, mode="stmt"),
    Mutant("pressuredoesnotwait", "PressureIntent.swift", "try await gate.waitUntilOpen()", None, mode="stmt"),
]
