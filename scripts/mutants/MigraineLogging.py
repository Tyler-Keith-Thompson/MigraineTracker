# Planted bugs for MigraineLogging; run with `just mutate MigraineLogging`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in
# Sources/MigraineLogging/<file> (or `nth=` picks one), and mode="stmt" replaces whole statements
# rather than an expression. Every mutant must be caught; one that survives needs a test, or a note
# here saying why it is equivalent to the original.
#
# Known equivalent mutants (they survive by design): none planted. Not planted: the log messages,
# which tests don't pin; the case lists of `leave` and the patterns of `abandon`, which aren't
# expressions (their statements and returns are planted); reading UnkeptMigraines before the log
# rather than after, which the record's API can't express: it answers `contains` alone, asked per
# migraine once the log is read; and taking a kept migraine out of the record when its write is
# queued rather than when the job runs, which moves a statement across a closure's edge
# (HealthSyncTests' catch-up before a kept migraine's save pins it).
# Nor, in TriggerSelection, the task of its own the save runs in, which isn't an expression or a
# statement apart from what it runs (TriggerSelectionTests' save that outlives a cancelled caller pins
# it), or `entry`, whose every case gives the one entry it holds.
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
U = "UnkeptMigraines.swift"
T = "TriggerSelection.swift"
G = "MigraineLogState+Triggers.swift"
L = "LostMigraines.swift"
E = "EntryEdit.swift"
P = "PendingHealthRemovals.swift"

# The branch values of each computed property, by occurrence in MigraineLogState.swift: a case
# label isn't an expression, so each mutant flips what a whole set of cases gives. The new values
# hold no `true`, `false` or `nil`, which would shift the occurrences the later mutants count.
MUTANTS = [
    # The record of migraines not kept, by occurrence of `unkept.remove(entry)`: the save's two
    # failures (0, 1) and the removal's two ends that leave the log without it (2, 3).
    Mutant("saverecordsnothing", S, "unkept.insert(entry)", "", mode="stmt"),
    Mutant("refusedsavekeepsrecord", S, "unkept.remove(entry)", "", nth=0, mode="stmt"),
    Mutant("failedsavekeepsrecord", S, "unkept.remove(entry)", "", nth=1, mode="stmt"),
    Mutant("removedkeepsrecord", S, "records.unkept.remove(entry)", "", nth=0, mode="stmt"),
    Mutant("notfoundkeepsrecord", S, "records.unkept.remove(entry)", "", nth=1, mode="stmt"),
    # By occurrence of the copy to Health: the removal's two failures, which keep the migraine (0, 1),
    # a screen going away (2) and an end it doesn't show (3). A failure that only takes it out of the
    # record, without the copy, leaves it for a catch-up a screen away.
    Mutant("refusedremovalcopiesnothing", S, "HealthSync.save(entry, to: health, records: records, on: queue)", "", nth=0, mode="stmt"),
    Mutant("failedremovalcopiesnothing", S, "HealthSync.save(entry, to: health, records: records, on: queue)", "", nth=1, mode="stmt"),
    Mutant("refusedremovalonlyrecords", S, "HealthSync.save(entry, to: health, records: records, on: queue)", "records.unkept.remove(entry)",
           nth=0, mode="stmt"),
    Mutant("failedremovalonlyrecords", S, "HealthSync.save(entry, to: health, records: records, on: queue)", "records.unkept.remove(entry)",
           nth=1, mode="stmt"),
    Mutant("leavecopiesnothing", S, "HealthSync.save(entry, to: health, records: records, on: queue)", "", nth=2, mode="stmt"),
    Mutant("abandoncopiesnothing", S, "HealthSync.save(entry, to: health, records: records, on: queue)", "", nth=3, mode="stmt"),
    # What the screen shows when it comes back, by occurrence of `return .ready`: after Undo or a kept
    # migraine (0) and after the rest (1), a removal under way among them.
    Mutant("leavekeepsundo", S, "return .ready", "return self", nth=0, mode="stmt"),
    Mutant("leavekeepsothers", S, "return .ready", "return self", nth=1, mode="stmt"),
    # What each state shows.
    Mutant("changesnever", S, "true", "1 == 0", nth=0),
    Mutant("changesalways", S, "false", "0 == 0", nth=0),
    Mutant("busynever", S, "true", "1 == 0", nth=1),
    Mutant("busyalways", S, "false", "0 == 0", nth=1),
    Mutant("undonever", S, "entry", "nil", nth=13),
    Mutant("unkeptnever", S, "entry", "nil", nth=18),
    Mutant("answersnever", S, "true", "1 == 0", nth=2),
    Mutant("answersalways", S, "false", "0 == 0", nth=2),
    Mutant("exchangealways", S, "guard self == expected else { return false }", "", mode="stmt"),
    Mutant("exchangereports", S, "        self = desired\n        return true", "        self = desired\n        return false", mode="stmt"),
    Mutant("undoninesec", S, "Duration.seconds(10)", "Duration.seconds(9)"),
    # The work each state waits on.
    Mutant("nosleep", S, "try await undoClock.sleep(for: Self.undoTime)", "", mode="stmt"),
    Mutant("cancelkeeps", S, "return nil", "return .kept(entry)", nth=0, mode="stmt"),
    Mutant("keptnotcopied", S, "HealthSync.keep(entry, migraineLog: log, health: health, records: records, on: queue)", "", mode="stmt"),
    Mutant("readyremoves", S, "return nil", "return .removed(MigraineEntry(start: Date()))", nth=2, mode="stmt"),
    # The save's two failures, by occurrence of `return .failed(entry)`: the log's error, then another kind.
    Mutant("savelogerrorlogged", S, "return .failed(entry)", "return .logged(entry)", nth=0, mode="stmt"),
    Mutant("savefailedlogged", S, "return .failed(entry)", "return .logged(entry)", nth=1, mode="stmt"),
    Mutant("removedkeepshealth", S, "HealthSync.delete(entry, from: health, removals: records.removals, on: queue)", "", nth=0, mode="stmt"),
    # Before `notfoundnotremoved`, whose new text adds a `return .notRemoved(entry)` ahead of this one.
    Mutant("removefaileddeletes", S, "return .notRemoved(entry)",
           "HealthSync.delete(entry, from: health, removals: records.removals, on: queue)\n                return .notRemoved(entry)",
           nth=0, mode="stmt"),
    # nth=1: the removal's second, when the log no longer holds the entry.
    Mutant("notfoundnotremoved", S, "return .removed(entry)", "return .notRemoved(entry)", nth=1, mode="stmt"),
    # The copy in Health. Each write runs only for the job that takes its migraine out of the record:
    # by occurrence of that guard, keeping (0) and saving (1).
    Mutant("removereportsabsent", U, "$0.remove(entry.id) != nil", "$0.remove(entry.id) == nil"),
    Mutant("insertreportsalways", U, "$0.insert(entry.id).inserted", "true"),
    Mutant("keepkeepsrecord", H, "guard records.unkept.remove(entry), entry.kind.isHeadache else { return }", "", nth=0, mode="stmt"),
    Mutant("savekeepsrecord", H, "guard records.unkept.remove(entry), entry.kind.isHeadache else { return }", "", nth=1, mode="stmt"),
    Mutant("keepignoresrecord", H, "records.unkept.remove(entry)", "records.unkept.remove(entry) || 0 == 0", nth=0),
    Mutant("saveignoresrecord", H, "records.unkept.remove(entry)", "records.unkept.remove(entry) || 0 == 0", nth=1),
    Mutant("keepasksalways", H, "guard needsAuthorization else { return write(entry, to: health, removals: records.removals) }", "", mode="stmt"),
    Mutant("keepneverasks", H, "guard needsAuthorization else { return write(entry, to: health, removals: records.removals) }",
           "return write(entry, to: health, removals: records.removals)", mode="stmt"),
    Mutant("keepsavesunkept", H, "saveAll(from: migraineLog, to: health, startedBefore: .distantFuture, excluding: records)",
           "saveAll(from: migraineLog, to: health, startedBefore: .distantFuture, excluding: HealthSyncRecords(unkept: UnkeptMigraines(), removals: records.removals))"),
    Mutant("savewhileunasked", H, "needsAuthorization ? nothing() : write(entry, to: health, removals: records.removals)",
           "write(entry, to: health, removals: records.removals)"),
    Mutant("catchupunasked", H, "guard !needsAuthorization else { return nothing() }", "", mode="stmt"),
    Mutant("catchupnorecord", H, "saveAll(from: migraineLog, to: health, startedBefore: clock.now, excluding: records)",
           "saveAll(from: migraineLog, to: health, startedBefore: clock.now, excluding: HealthSyncRecords(unkept: UnkeptMigraines(), removals: records.removals))"),
    Mutant("catchupkeepsunkept", H, "!records.unkept.contains(entry.id)", "0 == 0"),
    Mutant("catchupincludeslater", H, "entry.start < cutoff", "true"),
    Mutant("deletesnothing", H, "health.delete(entry)", "nothing() as any AsynchronousUnitOfWork<Void>"),

    # Only migraines and headaches reach Health: kept, saved, deleted, caught up.
    Mutant("everykindkept", H, "entry.kind.isHeadache", "true", nth=0),
    Mutant("everykindsaved", H, "entry.kind.isHeadache", "true", nth=1),
    Mutant("everykinddeleted", H, "entry.kind.isHeadache", "true", nth=2),
    Mutant("everykindcaughtup", H, "entry.kind.isHeadache", "true", nth=3),
    # Each end the screen shows carries its entry, whose kind its words name.
    Mutant("failedentrylost", S, "return .failed(entry)", "return .failed(MigraineEntry(start: entry.start))", mode="stmt", nth=0),
    Mutant("removedentrylost", S, "return .removed(entry)", "return .removed(MigraineEntry(start: entry.start))", mode="stmt", nth=0),
    # nth=2: `notfoundnotremoved` and `removefaileddeletes` each write one ahead of it.
    Mutant("notremovedentrylost", S, "return .notRemoved(entry)", "return .notRemoved(MigraineEntry(start: entry.start))", mode="stmt", nth=2),
    # The triggers a screen offers for an entry just logged. Listed from the end of
    # TriggerSelection.swift back, so each mutant's text adds nothing ahead of the next one's and
    # every `nth` counts occurrences in the file as written.
    Mutant("triggersunknownfailureassaved", T, ".notSaved(entry)", ".saved(entry)", nth=1),
    Mutant("triggersfailureassaved", T, ".notSaved(entry)", ".saved(entry)", nth=0),
    Mutant("triggerssavedunsaid", T, "                return .changed(entry.replacingTriggers(with: triggers))",
           "                return .saved(entry.replacingTriggers(with: triggers))", mode="stmt"),
    Mutant("triggerssavedasbefore", T, ".changed(entry.replacingTriggers(with: triggers))", ".changed(entry)"),
    Mutant("triggerssaveskipped", T, "                try await log.updateTriggers(of: entry, to: triggers).execute()", None, mode="stmt"),
    Mutant("triggersoutcomeofanyselection", T, "return nil", "return Optional(self)", mode="stmt"),
    Mutant("exchangetriggersreportsfailure", T, "        return true", "        return false", mode="stmt"),
    Mutant("exchangetriggerskeeps", T, "        self = desired", None, mode="stmt"),
    Mutant("exchangetriggersunchecked", T, "self == expected", "true"),
    Mutant("exchangetriggersreportssuccess", T, "return false", "return true", mode="stmt", nth=0),
    Mutant("choosingsavesnothing", T, "        return .saving(entry, triggers)", "        return .saved(entry)", mode="stmt"),
    Mutant("choosingsavesthesame", T, "triggers == entry.triggers", "false"),
    Mutant("choosingwhilesaving", T, "        if isSaving { return self }", None, mode="stmt"),
    Mutant("triggersfailedafterasave", T, "false", "true", nth=1),
    Mutant("triggersfailednever", T, "true", "false", nth=1),
    Mutant("triggerssavingafterfailure", T, "false", "true", nth=0),
    Mutant("triggerssavingnever", T, "true", "false", nth=0),
    Mutant("triggersshownempty", T, "entry.triggers", "Triggers()", nth=0),
    Mutant("triggersshownnotchosen", T, "chosen", "Triggers()", nth=1),
    Mutant("taggableinothers", G, "            return nil", "            return MigraineEntry(start: .distantPast)", mode="stmt"),
    Mutant("taggablenever", G, "return entry", "return nil", mode="stmt"),
    # Replacing a changed entry's copy (MT-141), last in HealthSync.swift, under names of its own, so
    # no `old` above gains an occurrence.
    Mutant("replacekeepsoriginal", H, "remove(original, from: health, removals: records.removals)", "nothing()"),
    Mutant("replaceremovesotherkinds", H, "original.kind.isHeadache", "true", nth=1),
    Mutant("replacewritesotherkinds", H, "changed.kind.isHeadache", "true"),
    Mutant("replacewritesunkept", H, "!records.unkept.contains(changed.id)", "0 == 0"),
    Mutant("replacewritesunasked", H, "needsAuthorization ? nothing() : health.save(changed).eraseToAnyUnitOfWork()", "health.save(changed).eraseToAnyUnitOfWork()"),
    # The mutant before this one writes the save into its new text, so this one's is the second.
    Mutant("replacewritesoriginal", H, "health.save(changed)", "health.save(original)", nth=1),
    # A save that failed with no screen showing it (MT-157).
    Mutant("lostentryunreported", S, "lost.insert(entry, change: .save)", "", mode="stmt"),
    Mutant("lostentrynotheld", L, "contents.entries.append(LostMigraine(entry: entry, change: failed, standing: .failed))", "", mode="stmt"),
    Mutant("lostagainasnew", L, "contents.entries.first(where: { $0.id == LostMigraine.Identifier(of: failed, to: entry) })", "nil"),
    Mutant("lostagainkeepstrying", L,
           "contents.replace(with: LostMigraine(entry: entry, change: failed, standing: held.standing == .tryingAgain ? .failedAgain : .failed))",
           "", mode="stmt"),
    Mutant("lostentriesunobserved", L, "access(keyPath: \\.entries)", "", mode="stmt"),
    Mutant("retrynotcopied", L, "result.abandon(health: health, records: records, lost: self, queue: queue)", "", mode="stmt", nth=0),
    Mutant("retrykeepssaving", L, "contents.replace(with: ended)", "", mode="stmt"),
    Mutant("retryuncounted", L, "$0.changeCount += 1", "()"),
    Mutant("retrywhilesaving", L, "lost.standing.canTryAgain", "0 == 0"),
    # By occurrence of `$0.standing == .done`: putting away the done, whether there are any (0) and
    # which go (1), and starting another try (2).
    Mutant("savedneverputaway", L, "$0.standing == .done", "0 == 1", nth=0),
    Mutant("lostputawaywithsaved", L, "$0.standing == .done", "0 == 0", nth=1),
    Mutant("retrykeepssaved", L, "$0.standing == .done", "0 == 1", nth=2),
    Mutant("dismissdropsall", L, "$0.id == id", "0 == 0", nth=0),
    Mutant("dismisswhilesaving", L, "$0.standing != .tryingAgain", "0 == 0"),
    Mutant("standinggiventoall", L, "$0.id == lost.id", "0 == 0"),
    # A removal that failed with no screen showing it (MT-170), after the save's, as the second's new
    # text holds the save's `old`.
    Mutant("lostremovalunreported", S, "lost.insert(entry, change: .removal)", "", mode="stmt"),
    Mutant("lostremovalassave", S, "lost.insert(entry, change: .removal)", "lost.insert(entry, change: .save)", mode="stmt"),
    Mutant("lostelsewhereasagain", L, "held.standing == .tryingAgain", "0 == 0"),
    Mutant("removalsavedagain", L, "MigraineLogState.remove(lost.entry, from: log, health: health, records: records, queue: queue)",
           "MigraineLogState.append(lost.entry, to: log, unkept: records.unkept)"),
    Mutant("retrynotmarked", L, "contents.replace(with: lost.standing(.tryingAgain))", "", mode="stmt"),
    Mutant("retryfailedasdone", L, "result.changesTheLog", "0 == 0", nth=0),
    Mutant("removalfailedasdone", L, "result.changesTheLog", "0 == 0", nth=1),
    # Edits: which records a change of an entry reaches, and what becomes of them.
    Mutant("changedentrykept", L, "contents.follow(edit, to: id)", "", mode="stmt"),
    Mutant("changedentryasanother", L, "lost.entry.id == id", "0 == 0"),
    Mutant("staleeditkept", L, "contents.entries.removeAll { $0.entry.id == id && $0.id == LostMigraine.Identifier(of: .edit(edit), to: $0.entry) }", "",
           mode="stmt"),
    Mutant("everyeditdropped", L, "$0.id == LostMigraine.Identifier(of: .edit(edit), to: $0.entry)", "0 == 0"),
    Mutant("removededitkept", L,
           "contents.entries.removeAll { $0.entry.id == entry.id && !($0.id.subject == .presence && $0.standing == .tryingAgain) }", "",
           mode="stmt"),
    Mutant("removedtryingdropped", L, "$0.id.subject == .presence && $0.standing == .tryingAgain", "0 == 1"),
    Mutant("removededittryingkept", L, "$0.id.subject == .presence", "0 == 0"),
    Mutant("removalkeepsedits", S, "lost.removed(entry)", "", mode="stmt"),
    Mutant("unseensaveuncounted", S, "lost.logChanged()", "", mode="stmt", nth=0),
    Mutant("unseenremovaluncounted", S, "lost.logChanged()", "", mode="stmt", nth=1),
    Mutant("unseenedituncounted", L, "logChanged()", "", mode="stmt", nth=0),
    Mutant("lostedituntold", L, "insert(entry, change: .edit(edit))", "", mode="stmt"),
    Mutant("retriededitunfollowed", L, "change { $0.follow(edit, to: lost.entry.id) }", "", mode="stmt"),
    Mutant("tryonanyentry", L, "$0.entry.id == lost.entry.id && $0.standing == .tryingAgain", "$0.standing == .tryingAgain"),
    Mutant("triestogether", L, "$0.entry.id == lost.entry.id && $0.standing == .tryingAgain", "0 == 1"),
    Mutant("editunapplied", E, "entry.replacingStart(with: start)", "entry"),
    Mutant("kindunapplied", E, "entry.replacingKind(with: kind)", "entry"),
    Mutant("triggersunapplied", E, "entry.replacingTriggers(with: triggers)", "entry"),
    Mutant("editrefusedasmade", E, "return false", "return 0 == 0", mode="stmt", nth=0),
    Mutant("editfailedasmade", E, "return false", "return 0 == 0", mode="stmt", nth=1),
    Mutant("editnotinhealth", E, "true", "0 == 1", nth=1),
    Mutant("triggersinhealth", E, "false", "0 == 0", nth=2),
    # The removals still to be made (MT-157), each `nth` as the file is written: recorded as they are
    # asked for (0) and as their job starts (1); forgotten with no Health data (0), never asked (1) and
    # made (2). The retries come before the write whose new text drops a read of the record.
    Mutant("removalrecordedlate", H, "removals.insert(entry.id)", "", nth=0, mode="stmt"),
    Mutant("removalnotrecordedagain", H, "removals.insert(entry.id)", "", nth=1, mode="stmt"),
    Mutant("replacerecordedlate", H, "records.removals.insert(original.id)", "", mode="stmt"),
    Mutant("replacerecordsotherkinds", H, "original.kind.isHeadache", "true", nth=0),
    Mutant("noremovalwithouthealth", H, "removals.remove(entry.id)", "", nth=0, mode="stmt"),
    Mutant("removalkeptunasked", H, "removals.remove(entry.id)", "", nth=1, mode="stmt"),
    Mutant("maderemovalremembered", H, "removals.remove(entry.id)", "", nth=2, mode="stmt"),
    Mutant("refusedremovalforgotten", H, "(try? await health.needsAuthorization().execute()) == true", "0 == 0"),
    Mutant("firstgrantremovesnothing", H, "removeWaiting(records.removals, from: health)", "nothing()", nth=0),
    Mutant("refusalretriesall", H, "throw HealthServiceError.notAuthorized", "", nth=1, mode="stmt"),
    Mutant("catchupretriesnothing", H, "removals.identifiers", "Set<UUID>()", nth=1),
    Mutant("catchupwriteswaiting", H, "!waiting.contains($0.id)", "0 == 0"),
    Mutant("replacewritesbeforeremoval", H, "!records.removals.identifiers.contains(changed.id)", "0 == 0"),
    Mutant("writebeforeremoval", H, "guard removals.identifiers.contains(entry.id) else { return health.save(entry).eraseToAnyUnitOfWork() }",
           "return health.save(entry).eraseToAnyUnitOfWork()", mode="stmt"),
    Mutant("pendinginsertnothing", P, "_ = $0.insert(identifier)", "", mode="stmt"),
    Mutant("pendingremovenothing", P, "_ = $0.remove(identifier)", "", mode="stmt"),
    Mutant("pendingnotkept", P, "defaults.set(changed.map(\\.uuidString).sorted(), forKey: Self.key)", "", mode="stmt"),
    Mutant("pendingneverforgotten", P, "changed != current", "changed.count > current.count"),
]
