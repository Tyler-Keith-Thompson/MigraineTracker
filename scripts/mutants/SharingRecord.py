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

MUTANTS = [
    # What is kept: 30 days, an item exactly 30 days old included, at most 2,000, newest first, the
    # one recorded later first on a tie.
    Mutant("agestrict", R, "$0.element.sentAt >= oldestKept", "$0.element.sentAt > oldestKept"),
    Mutant("noagelimit", R, "$0.element.sentAt >= oldestKept", "true"),
    Mutant("shorterage", R, "30 * 24 * 60 * 60", "29 * 24 * 60 * 60"),
    Mutant("smallercap", R, "maximumCount = 2_000", "maximumCount = 1_999"),
    Mutant("nocap", R, "newestFirst.prefix(maximumCount)", "newestFirst.prefix(Int.max)"),
    Mutant("oldestfirst", R, "first.element.sentAt > second.element.sentAt", "first.element.sentAt < second.element.sentAt"),
    Mutant("tieearlierfirst", R, "first.offset > second.offset", "first.offset < second.offset"),
    # The store: what waits for a key is kept, written once a key is there, and dropped on delete.
    Mutant("pendinglostonfailure", S, "pending.append(contentsOf: items)\n        try writePending(now: now)",
           "do { pending.append(contentsOf: items); try writePending(now: now) } catch { pending = []; throw error }"),
    Mutant("pendingnotread", S, "written + Self.new(pending, besides: written)", "written"),
    Mutant("pendingkeptafterwrite", S, "        kept = updated\n        pending = []", "        kept = updated"),
    Mutant("deletekeepspending", S, "        pending = []\n        try storage.remove()", "        try storage.remove()"),
    Mutant("deletekeepsmemory", S, "        try storage.remove()\n        kept = []", "        try storage.remove()"),
    Mutant("noprune", S, "updated = updated.filter { keptItems.contains($0.item.id) }", "", mode="stmt"),
    Mutant("recordingnothingwrites", S, "guard !items.isEmpty else { return }", "", mode="stmt"),
    Mutant("unopenedfails", S, "passedOver += 1\n                continue", "throw .cannotRead"),
    # The keys: made for the app's own records, the race read again, a lost key passed over.
    Mutant("personallogged", K, "makeDataKey(for: .background)", "makeDataKey(for: .personLogged)"),
    Mutant("racefails", K, "guard let key = try? dataKeyStore.dataKey() else { throw .dataKeyUnavailable }\n                return key",
           "throw .dataKeyUnavailable"),
    Mutant("missingkeyfails", K, "} catch .missing {\n            return nil", "} catch .missing {\n            throw .dataKeyUnavailable"),
    Mutant("lockedpassedover", K, "        } catch {\n            throw .dataKeyUnavailable\n        }\n    }\n}",
           "        } catch {\n            return nil\n        }\n    }\n}"),
    # The file: out of backups, and gone when deleted.
    Mutant("backedup", F, "values.isExcludedFromBackup = true", "values.isExcludedFromBackup = false"),
    Mutant("fileleft", F, "try FileManager.default.removeItem(at: url)", "", mode="stmt"),
    # The export.
    Mutant("nodestination", E, "\"destination\": destination.name", "\"destination\": kind.rawValue"),
    Mutant("nosenttime", E, "\"sent\": sentAt.exportTimestamp", "\"sent\": \"\""),
    Mutant("notexttfallback", E, "exported[\"sentText\"] = String(bytes: json, encoding: .utf8) ?? json.base64EncodedString()", "", mode="stmt"),
    # An item recorded again by its identifier is kept once, as first recorded.
    Mutant("nodedupe", S, "items.filter { seen.insert($0.id).inserted }", "items"),
    Mutant("pendingnotdeduped", S, "written + Self.new(pending, besides: written)", "written + pending"),
    Mutant("writtentwice", S, "for item in Self.new(pending, besides: updated.map(\\.item)) {", "for item in pending {"),
    Mutant("dupewithincall", S, "var seen = Set(recorded.map(\\.id))\n        return items.filter { seen.insert($0.id).inserted }", "let seen = Set(recorded.map(\\.id))\n        return items.filter { !seen.contains($0.id) }"),
]
