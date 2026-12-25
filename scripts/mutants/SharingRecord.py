# Planted bugs for SharingRecord; run with `just mutate SharingRecord`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/SharingRecord/<file>
# (or `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression.
# Every mutant must be caught; one that survives needs a test, or a note here saying why it is
# equivalent to the original.
#
# Known equivalent mutants (they survive by design): none.
#
# Not planted: the file written atomically and with complete-until-first-unlock protection. Neither
# shows on the Mac, where the tests run: no write is cut short, and the protection classes are iOS's.
#
# Not planted: the per-identifier key cache in loaded(). Without it each item asks the key store
# again and gets the same key, so what is read is the same; it only saves Keychain reads.
#
# Not planted: SharedItem.prettyJSON's options other than sorted keys (pretty printing, unescaped
# slashes, fragments). The pretty-printed test pins the first two; a fragment is never recorded.
#
# SharingRecord.pins.json beside this file names the tests that caught each mutant; `just mutate`
# writes it, and it is committed. LIMIT, when set, is how many seconds a bundle may run under a
# mutant before it counts as caught (120 by default).

TESTS = ["SharingRecordTests"]

R = "SharingRecordRetention.swift"
S = "SealedSharingRecord.swift"
K = "SharingRecordKeys.swift"
F = "SharingRecordStorage.swift"
E = "SharingRecordExport.swift"
V = "SharedField.swift"
I = "SharedItem.swift"

MUTANTS = [
    # What is kept: 30 days, an item exactly 30 days old included, newest first, the one recorded
    # later first on a tie, each kind held to its own cap: 2,000 usage events and log lines together,
    # 200 exports of performance data, 3,000 flag checks.
    Mutant("agestrict", R, "$0.element.sentAt >= oldestKept", "$0.element.sentAt > oldestKept"),
    Mutant("noagelimit", R, "$0.element.sentAt >= oldestKept", "true"),
    Mutant("shorterage", R, "30 * 24 * 60 * 60", "29 * 24 * 60 * 60"),
    Mutant("smallercap", R, "2_000", "1_999"),
    Mutant("nocap", R, "return count <= pool.maximumCount", "return true", mode="stmt"),
    Mutant("capexclusive", R, "count <= pool.maximumCount", "count < pool.maximumCount"),
    Mutant("onepool", R, "RetentionPool(item.kind)", "RetentionPool.usageAndLogs"),
    # Statements of RetentionPool.init, as a case label is no expression; logsapart's is the first
    # `self = .usageAndLogs`, before the two the mutants above it write.
    Mutant("performancesharescap", R, "self = .performanceData", "self = .usageAndLogs", mode="stmt"),
    Mutant("flagssharecap", R, "self = .flagChecks", "self = .usageAndLogs", mode="stmt"),
    Mutant("logsapart", R, "self = .usageAndLogs", "self = kind == .logLine ? .flagChecks : .usageAndLogs", mode="stmt",
           nth=0),
    # The literal alone; the first `200` is the comment's.
    Mutant("smallerperformancecap", R, "200", "199", nth=1),
    Mutant("smallerflagcap", R, "3_000", "2_999"),
    Mutant("oldestfirst", R, "first.element.sentAt > second.element.sentAt", "first.element.sentAt < second.element.sentAt"),
    Mutant("tieearlierfirst", R, "first.offset > second.offset", "first.offset < second.offset"),
    # The store: what waits for a key is kept, written once a key is there, and dropped on delete.
    Mutant("pendinglostonfailure", S, "pending.append(contentsOf: items)\n        try writePending(now: now)",
           "do { pending.append(contentsOf: items); try writePending(now: now) } catch { pending = []; throw error }", mode="stmt"),
    Mutant("pendingnotread", S, "written + Self.new(pending, besides: written)", "written"),
    Mutant("pendingkeptafterwrite", S, "        kept = updated\n        pending = []", "        kept = updated", mode="stmt"),
    # Statements of removeAll() alone; the second `pending = []` is removeAll's, as
    # pendinglostonfailure writes the first into record().
    Mutant("deletekeepspending", S, "pending = []", "", mode="stmt", nth=1),
    Mutant("deletekeepsmemory", S, "kept = []", "", mode="stmt"),
    Mutant("noprune", S, "updated = updated.filter { keptItems.contains($0.item.id) }", "", mode="stmt"),
    Mutant("recordingnothingwrites", S, "guard !items.isEmpty else { return }", "", mode="stmt"),
    Mutant("unopenedfails", S, "passedOver += 1\n                continue", "throw .cannotRead", mode="stmt"),
    # The keys: made for the app's own records, the race read again, a lost key passed over.
    Mutant("personallogged", K, "dataKeyStore.makeDataKey(for: .background)", "dataKeyStore.makeDataKey(for: .personLogged)"),
    Mutant("racefails", K, "guard let key = try? dataKeyStore.dataKey() else { throw .dataKeyUnavailable }\n                return key",
           "throw .dataKeyUnavailable", mode="stmt"),
    # The first `return nil`, a missing key's; the last `throw .dataKeyUnavailable`, the sixth once
    # racefails and missingkeyfails have written theirs, any other failure's.
    Mutant("missingkeyfails", K, "return nil", "throw .dataKeyUnavailable", mode="stmt", nth=0),
    Mutant("lockedpassedover", K, "throw .dataKeyUnavailable", "return nil", mode="stmt", nth=5),
    # The file: out of backups, and gone when deleted.
    Mutant("backedup", F, "values.isExcludedFromBackup = true", "values.isExcludedFromBackup = false"),
    Mutant("fileleft", F, "try FileManager.default.removeItem(at: url)", "", mode="stmt"),
    # The export.
    Mutant("nodestination", E, "destination.name", "kind.rawValue"),
    Mutant("nosenttime", E, "sentAt.exportTimestamp", "\"\""),
    # Performance data goes as its values, naming the encoding it went in; the rest as sent.
    Mutant("valuesassentjson", E, "kind.isRecordedAsSent", "true"),
    Mutant("sentjsonasvalues", E, "kind.isRecordedAsSent", "false"),
    Mutant("nosentas", E, "exported[\"sentAs\"] = \"OTLP protobuf\"", "", mode="stmt"),
    Mutant("everythingassent", I, "self != .performanceData", "true"),
    Mutant("notexttfallback", E, "exported[\"sentText\"] = String(bytes: json, encoding: .utf8) ?? json.base64EncodedString()", "", mode="stmt"),
    # An item recorded again by its identifier is kept once, as first recorded.
    Mutant("nodedupe", S, "items.filter { seen.insert($0.id).inserted }", "items"),
    Mutant("pendingnotdeduped", S, "written + Self.new(pending, besides: written)", "written + pending"),
    Mutant("writtentwice", S, "Self.new(pending, besides: updated.map(\\.item))", "pending"),
    # The filter alone, inside nodedupe's mutant.
    Mutant("dupewithincall", S, "seen.insert($0.id).inserted", "!seen.contains($0.id)"),
]
