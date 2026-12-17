# Planted bugs for MigraineLogging; run with `just mutate MigraineLogging`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in
# Sources/MigraineLogging/<file> (or `nth=` picks one), and mode="stmt" replaces whole statements
# rather than an expression. Every mutant must be caught; one that survives needs a test, or a note
# here saying why it is equivalent to the original.
#
# Known equivalent mutants (they survive by design): none planted. Not planted: the log messages,
# which tests don't pin.
#
# MigraineLogging.pins.json beside this file names the tests that caught each mutant; `just mutate`
# writes it, and it is committed. LIMIT, when set, is how many seconds a bundle may run under a
# mutant before it counts as caught (120 by default).

TESTS = ["MigraineLoggingTests"]

S = "MigraineLogState.swift"
H = "HealthSync.swift"

# The branch values of each computed property, by occurrence in MigraineLogState.swift: a case
# label isn't an expression, so each mutant flips what a whole set of cases gives. The new values
# hold no `true`, `false` or `nil`, which would shift the occurrences the later mutants count.
MUTANTS = [
    # What each state shows.
    Mutant("changesnever", S, "true", "1 == 0", nth=0),
    Mutant("changesalways", S, "false", "0 == 0", nth=0),
    Mutant("busynever", S, "true", "1 == 0", nth=1),
    Mutant("busyalways", S, "false", "0 == 0", nth=1),
    Mutant("undonever", S, "entry", "nil", nth=11),
    Mutant("unkeptnever", S, "entry", "nil", nth=16),
    Mutant("answersnever", S, "true", "1 == 0", nth=2),
    Mutant("answersalways", S, "false", "0 == 0", nth=2),
    Mutant("exchangealways", S, "guard self == expected else { return false }", "", mode="stmt"),
    Mutant("exchangereports", S, "        self = desired\n        return true", "        self = desired\n        return false", mode="stmt"),
    Mutant("undoninesec", S, "Duration.seconds(10)", "Duration.seconds(9)"),
    # The work each state waits on.
    Mutant("nosleep", S, "try await undoClock.sleep(for: Self.undoTime)", "", mode="stmt"),
    Mutant("cancelkeeps", S, "return nil", "return .kept(entry)", nth=0, mode="stmt"),
    Mutant("keptnotcopied", S, "HealthSync.keep(entry, migraineLog: log, health: health, on: queue)", "", mode="stmt"),
    Mutant("readyremoves", S, "return nil", "return .removed", nth=2, mode="stmt"),
    Mutant("savefailedlogged", S, "logger.error(\"Logging a migraine failed: \\(String(describing: error), privacy: .private)\")\n                return .failed",
           "return .logged(entry)", mode="stmt"),
    Mutant("savelogerrorlogged", S, "logger.error(\"Logging a migraine failed: \\(String(describing: error), privacy: .public)\")\n                return .failed",
           "return .logged(entry)", mode="stmt"),
    Mutant("removedkeepshealth", S, "try await log.remove(entry).execute()\n                HealthSync.delete(entry, from: health, on: queue)",
           "try await log.remove(entry).execute()", mode="stmt"),
    Mutant("notfoundnotremoved", S, "logger.notice(\"The migraine to undo was no longer in the log\")\n                HealthSync.delete(entry, from: health, on: queue)\n                return .removed",
           "return .notRemoved", mode="stmt"),
    Mutant("removefaileddeletes", S, "logger.error(\"Removing a migraine failed: \\(String(describing: error), privacy: .public)\")\n                return .notRemoved",
           "HealthSync.delete(entry, from: health, on: queue)\n                return .notRemoved", mode="stmt"),
    # The copy in Health.
    Mutant("keepasksalways", H, "guard needsAuthorization else { return health.save(entry).eraseToAnyUnitOfWork() }", "", mode="stmt"),
    Mutant("keepneverasks", H, "guard needsAuthorization else { return health.save(entry).eraseToAnyUnitOfWork() }",
           "return health.save(entry).eraseToAnyUnitOfWork()", mode="stmt"),
    Mutant("savewhileunasked", H, "needsAuthorization ? nothing() : health.save(entry).eraseToAnyUnitOfWork()", "health.save(entry).eraseToAnyUnitOfWork()"),
    Mutant("catchupunasked", H, "guard !needsAuthorization else { return nothing() }", "", mode="stmt"),
    Mutant("catchupkeepsunkept", H, "excluded?.id", "nil"),
    Mutant("catchupincludeslater", H, "entry.start < cutoff", "true"),
    Mutant("deletesnothing", H, "health.delete(entry)", "nothing() as any AsynchronousUnitOfWork<Void>"),
]
