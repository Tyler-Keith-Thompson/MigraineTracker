# Planted bugs for Hunches; run with `just mutate Hunches`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/Hunches/<file>
# (or `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression.
# Every mutant must be caught; one that survives needs a test, or a note here saying why it is
# equivalent to the original.
#
# Known equivalent mutants (they survive by design): none.
#
# Not planted: the failures remembered for the life of the process (lastsForTheProcess). Forgetting
# one only reads the Keychain again on the next call, which fails the same way, so every call
# answers alike; it saves a Keychain read, which no test observes.
#
# Not planted: the file written atomically and with complete-until-first-unlock protection. Neither
# shows on the Mac, where the tests run: no write is cut short, and the protection classes are iOS's.
#
# Not planted: the sealed hunch's authentication label. Sealing and opening both read the one label,
# so a changed one still opens everything this version sealed; it keeps a reading or an entry sealed
# under the same key from opening as a hunch, which no test can make.
#
# Hunches.pins.json beside this file names the tests that caught each mutant; `just mutate` writes
# it, and it is committed. LIMIT, when set, is how many seconds a bundle may run under a mutant
# before it counts as caught (120 by default).

TESTS = ["HunchesTests"]

H = "Hunch.swift"
C = "HunchCondition.swift"
L = "SealedHunch.swift"
A = "SealedHunches.swift"
S = "HunchStore.swift"
F = "HunchStorage.swift"
K = "HunchDataKeySource.swift"

MUTANTS = [
    # The rule.
    Mutant("noconditionsallowed", H, "!conditions.isEmpty", "true"),
    Mutant("fourconditionsallowed", H, "conditions.count <= Self.maximumConditionCount", "true"),
    Mutant("maximumtwo", H, "conditions.count <= Self.maximumConditionCount", "conditions.count <= 2"),
    Mutant("nonfinitethreshold", C, "threshold.isFinite", "true"),
    Mutant("negativechangeallowed", C, "measure == .level || threshold >= 0", "true"),
    Mutant("negativelevelrefused", C, "measure == .level || threshold >= 0", "threshold >= 0"),
    Mutant("zerochangerefused", C, "measure == .level || threshold >= 0", "measure == .level || threshold > 0"),
    Mutant("infiniteholds", C, "value.isFinite", "true"),
    Mutant("changesignignored", C, "threshold * (direction == .atOrBelow ? -1 : 1)", "threshold"),
    Mutant("belowstrict", C, "value <= bound", "value < bound"),
    Mutant("abovestrict", C, "value >= bound", "value > bound"),
    # How it is sealed.
    Mutant("tombstonelive", L, "hunch == nil ? 1 : 0", "0"),
    Mutant("conditionslotsshifted", L, "84 + slot * Self.conditionByteCount", "85 + slot * Self.conditionByteCount"),
    Mutant("othernamedropped", L, "Data(painName.description.utf8)", "Data()"),
    Mutant("changetimedropped", L, "modified.timeIntervalSinceReferenceDate", "0", nth=0),
    Mutant("receivedunsynced", L, "synced = true", "synced = false", mode="stmt"),
    Mutant("migraineasheadache", L, "return 1", "return 2", mode="stmt"),
    # The records.
    Mutant("keepalwaysadds", A, "!found", "true"),
    Mutant("removemissingquiet", A, "guard found else { throw .hunchNotFound }", "_ = found", mode="stmt"),
    Mutant("removeremovesevery", A, "opened.id == id", "true"),
    Mutant("markedwhateversent", A, "sent[updated[index].name] == updated[index].sealed", "sent[updated[index].name] != nil"),
    Mutant("limitignored", A, "loaded().filter { !$0.synced }.prefix(limit).map(\\.record)", "loaded().filter { !$0.synced }.map(\\.record)"),
    Mutant("remotealwayswins", A, "LastWriterWins.prefers(remote.version, over: local)", "true"),
    Mutant("localwinnernotresent", A, "local == remote.version", "true"),
    Mutant("damagedreceivethrows", A, "continue", "throw .damagedHunch", nth=0, mode="stmt"),
    Mutant("emptyreceivemakeskey", A, "guard !records.isEmpty else { return }", "", mode="stmt"),
    Mutant("markallunsyncednothing", A, "updated.contains(where: \\.synced)", "false"),
    Mutant("missingkeysremembered", A, "error == .missingDataKey || error == .wrongDataKey", "false"),
    Mutant("removemissingkeepsall", A, "!missing.contains($0.keyIdentifier)", "true"),
    Mutant("keepwaitsongate", A, ".personLogged", ".background", nth=0),
    Mutant("startoverwaitsongate", A, ".personLogged", ".background", nth=1),
    Mutant("readmakeskey", A, "try dataKeys.heldDataKey()", "try dataKeys.dataKey(sealedHunchesExist: false, for: .background)"),
    # The store, its revision and its file.
    Mutant("defaultnotcached", S, ".cached", "Scope.unique as Scope", nth=0),
    Mutant("filenotcached", S, ".cached", "Scope.unique as Scope", nth=1),
    Mutant("keepnorevision", S, "changes.advance()", "", nth=0, mode="stmt"),
    Mutant("removenorevision", S, "changes.advance()", "", nth=1, mode="stmt"),
    Mutant("receivenorevision", S, "changes.advance()", "", nth=2, mode="stmt"),
    Mutant("startovernorevision", S, "changes.advance()", "", nth=3, mode="stmt"),
    Mutant("missingfileread", F, "FileManager.default.fileExists(atPath: url.path)", "true"),
    Mutant("backedup", F, "values.isExcludedFromBackup = true", "values.isExcludedFromBackup = false", mode="stmt"),
    # The key.
    Mutant("keyoversealed", K, "!sealedHunchesExist", "true"),
    Mutant("alreadyexistsfails", K, "return try dataKeyStore.dataKey()", "throw .alreadyExists", nth=1, mode="stmt"),
]
