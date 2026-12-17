# Planted bugs for MigraineLogging; run with `just mutate MigraineLogging`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in
# Sources/MigraineLogging/<file> (or `nth=` picks one), and mode="stmt" replaces whole statements
# rather than an expression. Every mutant must be caught; one that survives needs a test, or a note
# here saying why it is equivalent to the original.
#
# Known equivalent mutants (they survive by design): none planted. Not planted: the log messages,
# which tests don't pin; the case lists of `release(from:)`, which aren't expressions (its one
# statement is planted); and reading UnkeptMigraines before the log rather than after, which the
# record's API can't express: it answers `contains` alone, asked per migraine once the log is read.
#
# The record's planted bugs come first and the statements they wrap are left whole, so the later
# mutants find their text, and every `nth` counts occurrences in the file as written.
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
    # The record of migraines not kept, by occurrence of `unkept.remove(entry)`: a cancelled save (0),
    # the save's two failures (1, 2), the removal's four ends (3 to 6), and a screen going away (7).
    Mutant("saverecordsnothing", S, "unkept.insert(entry)", "", mode="stmt"),
    Mutant("cancelledsavekeepsrecord", S, "unkept.remove(entry)", "", nth=0, mode="stmt"),
    Mutant("everysavekeptatonce", S, "Task.isCancelled", "0 == 0", nth=1),
    Mutant("refusedsavekeepsrecord", S, "unkept.remove(entry)", "", nth=1, mode="stmt"),
    Mutant("failedsavekeepsrecord", S, "unkept.remove(entry)", "", nth=2, mode="stmt"),
    Mutant("removedkeepsrecord", S, "unkept.remove(entry)", "", nth=3, mode="stmt"),
    Mutant("notfoundkeepsrecord", S, "unkept.remove(entry)", "", nth=4, mode="stmt"),
    Mutant("refusedremovalkeepsrecord", S, "unkept.remove(entry)", "", nth=5, mode="stmt"),
    Mutant("failedremovalkeepsrecord", S, "unkept.remove(entry)", "", nth=6, mode="stmt"),
    Mutant("releasesnothing", S, "unkept.remove(entry)", "", nth=7, mode="stmt"),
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
    Mutant("keptnotcopied", S, "HealthSync.keep(entry, migraineLog: log, health: health, unkept: unkept, on: queue)", "", mode="stmt"),
    Mutant("readyremoves", S, "return nil", "return .removed", nth=2, mode="stmt"),
    # The save's two failures, by occurrence of `return .failed`: the log's error, then another kind.
    Mutant("savelogerrorlogged", S, "return .failed", "return .logged(entry)", nth=0, mode="stmt"),
    Mutant("savefailedlogged", S, "return .failed", "return .logged(entry)", nth=1, mode="stmt"),
    Mutant("removedkeepshealth", S, "HealthSync.delete(entry, from: health, on: queue)", "", nth=0, mode="stmt"),
    # Before `notfoundnotremoved`, whose new text adds a `return .notRemoved` ahead of this one.
    Mutant("removefaileddeletes", S, "return .notRemoved", "HealthSync.delete(entry, from: health, on: queue)\n                return .notRemoved",
           nth=0, mode="stmt"),
    # nth=2: `readyremoves` adds a `return .removed` ahead of both of the removal's.
    Mutant("notfoundnotremoved", S, "return .removed", "return .notRemoved", nth=2, mode="stmt"),
    # The copy in Health.
    Mutant("keepkeepsrecord", H, "unkept.remove(entry)", "", nth=0, mode="stmt"),
    Mutant("savekeepsrecord", H, "unkept.remove(entry)", "", nth=1, mode="stmt"),
    Mutant("keepasksalways", H, "guard needsAuthorization else { return health.save(entry).eraseToAnyUnitOfWork() }", "", mode="stmt"),
    Mutant("keepneverasks", H, "guard needsAuthorization else { return health.save(entry).eraseToAnyUnitOfWork() }",
           "return health.save(entry).eraseToAnyUnitOfWork()", mode="stmt"),
    Mutant("keepsavesunkept", H, "saveAll(from: migraineLog, to: health, startedBefore: .distantFuture, excluding: unkept)",
           "saveAll(from: migraineLog, to: health, startedBefore: .distantFuture, excluding: UnkeptMigraines())"),
    Mutant("savewhileunasked", H, "needsAuthorization ? nothing() : health.save(entry).eraseToAnyUnitOfWork()", "health.save(entry).eraseToAnyUnitOfWork()"),
    Mutant("catchupunasked", H, "guard !needsAuthorization else { return nothing() }", "", mode="stmt"),
    Mutant("catchupnorecord", H, "saveAll(from: migraineLog, to: health, startedBefore: clock.now, excluding: unkept)",
           "saveAll(from: migraineLog, to: health, startedBefore: clock.now, excluding: UnkeptMigraines())"),
    Mutant("catchupkeepsunkept", H, "!unkept.contains(entry.id)", "0 == 0"),
    Mutant("catchupincludeslater", H, "entry.start < cutoff", "true"),
    Mutant("deletesnothing", H, "health.delete(entry)", "nothing() as any AsynchronousUnitOfWork<Void>"),
]
