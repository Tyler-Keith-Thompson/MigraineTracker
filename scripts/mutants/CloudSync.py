# Planted bugs for CloudSync; run with `just mutate CloudSync`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/CloudSync/<file>
# (or `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression.
# Every mutant must be caught; one that survives needs a test, or a note here saying why it is
# equivalent to the original.
#
# Known equivalent mutants (they survive by design): readingconflictskeptasentries. A reading or
# summary iCloud answers with is this device's own, by its name (each name a UUID it gave), so the
# history's receive, which merges by name, keeps nothing of it.
#
# Not planted: RecordSyncEngine.swift and _RecordSync.swift, the adapter over CKSyncEngine and
# CKContainer. CloudKit refuses a process without the app's iCloud entitlement, which no test
# bundle has, so no test can call them; what they decide themselves (how a CKError reads, how a
# record is laid out in CloudKit, what the engine's events leave and which engine's count) is in
# RecordSyncError+CloudKit.swift, CloudRecord+CloudKit.swift and SyncEngineEvents.swift, planted
# below.
#
# Not planted: the order of a deleted zone's marking and the state's write in takeIn. Writing the
# state first is a move of statements, which no one expression or statement swap makes without
# overlapping the mutants planted on the marking itself;
# aDeletedZoneMarksEveryRecordUnsyncedBeforeTheStateThatFoundItIsWritten pins the order.
#
# Not planted: the status of `.accountTemporarilyUnavailable`. It shares a case of a switch
# expression with `.accountChanged` and `.failure`, which no mutant can split without leaving a
# duplicate case; aFailureOfICloudEndsThePassSayingWhy pins it, and
# temporarilyunavailableasnotauthenticated plants the mapping from CloudKit.
#
# `offdoesntstop` negates whether a change stops the others, so off stops none and on stops them;
# the off half is what a test pins, as an on stopping a pass is harmless.
#
# Not planted: the `.cancelled` case of the pass's status mapping. Its `throw` sits in a switch
# expression, which a statement mutant can't hold; `cancellationasstatus` plants the same bug where
# the pass catches a cancellation itself.
#
# Not planted: UnkeptArrivals.removeFirst. Its guard is never false, as the one caller removes only
# after `first` gave one; without its removal every pass takes the same arrival in for ever, a hang
# that only the time limit ends.
#
# Not planted: the scope of each Factory (`.cached`). A second resolution of the in-memory state
# store or of the sync is the same object to every test that resolves it once.
#
# Not planted: the logging, and the file protection and backup exclusion the state file is written
# with, which only the device's file system enforces.
#
# CloudSync.pins.json beside this file names the tests that caught each mutant; `just mutate`
# writes it, and it is committed. LIMIT, when set, is how many seconds a bundle may run under a
# mutant before it counts as caught (120 by default).

TESTS = ["CloudSyncTests"]

P = "SyncPass.swift"
D = "DeviceSync.swift"
K = "RecordKind.swift"
V = "SyncEnvelope.swift"
E = "RecordSyncError+CloudKit.swift"
C = "CloudRecord+CloudKit.swift"
F = "SyncStateStore.swift"
Q = "SyncPasses.swift"
G = "SyncEngineEvents.swift"
U = "UnkeptArrivals.swift"
A = "Arrival.swift"

X = "CloudKitErrorDescription.swift"

MUTANTS = [
    # Settings' switch. `state.engineState = nil` and `state.inbox = []` occur when the account
    # changes under a pass, then when an account is first taken; `try await recordSync.stop().execute()`
    # when the switch is set, when the account changes, then when another account is signed in.
    Mutant("switchkeepsaccount", P, "state.account = nil", "", mode="stmt"),
    Mutant("switchalwayson", P, "state.enabled = enabled", "state.enabled = true", mode="stmt"),
    Mutant("switchdoesntstop", P, "try await recordSync.stop().execute()", "", mode="stmt", nth=0),
    # `return .notSyncing(.unavailable)` occurs where the switch's state can't be written, where the
    # state can't be read, for any other error, then for an account that is unavailable for now.
    Mutant("switchwritefailuresyncing", P, "return .notSyncing(.unavailable)", "return .syncing", mode="stmt", nth=0),

    # The pass's gates.
    Mutant("readfailureoff", P, "return .notSyncing(.unavailable)", "return .off", mode="stmt", nth=1),
    Mutant("othererrorsyncing", P, "return .notSyncing(.unavailable)", "return .syncing", mode="stmt", nth=2),
    Mutant("unavailableasnoaccount", P, "return .notSyncing(.unavailable)", "return .noAccount", mode="stmt", nth=3),
    Mutant("offsyncs", P, "guard state.enabled else { return .off }", "", mode="stmt"),
    Mutant("nokeysyncs", P, "!keys.isEmpty", "true"),
    Mutant("restrictedasunavailable", P, "return .notSyncing(.restricted)", "return .notSyncing(.unavailable)", mode="stmt"),
    # `.noAccount` occurs as the account's case, where the account says so, then where a call is
    # refused for want of one; `unavailableasnoaccount` writes a `return .noAccount` after the first.
    Mutant("noaccountasunavailable", P, "return .noAccount", "return .notSyncing(.unavailable)", mode="stmt", nth=0),
    Mutant("notauthenticatedasunavailable", P, ".noAccount", ".notSyncing(.unavailable)", nth=3),
    Mutant("offlineasunavailable", P, ".notSyncing(.offline)", ".notSyncing(.unavailable)"),
    Mutant("fullasunavailable", P, ".notSyncing(.iCloudFull)", ".notSyncing(.unavailable)"),
    Mutant("cancellationasstatus", P, "throw CancellationError()", "return .notSyncing(.unavailable)", mode="stmt", nth=0),

    # Accounts.
    Mutant("accountchangenotretried", P, "afterAccountChange ? .notSyncing(.unavailable) : try await run(afterAccountChange: true)",
           ".notSyncing(.unavailable)"),
    Mutant("accountchangeretriedforever", P, "try await run(afterAccountChange: true)", "try await run(afterAccountChange: false)"),
    Mutant("accountchangenotstopped", P, "try await recordSync.stop().execute()", "", mode="stmt", nth=1),
    Mutant("accountchangekeepsenginestate", P, "state.engineState = nil", "", mode="stmt", nth=0),
    Mutant("accountchangekeepsinbox", P, "state.inbox = []", "", mode="stmt", nth=0),
    Mutant("otheraccountmerged", P, "synced != identifier", "false"),
    Mutant("otheraccountnotstopped", P, "try await recordSync.stop().execute()", "", mode="stmt", nth=2),
    Mutant("adoptionkeepsenginestate", P, "state.engineState = nil", "", mode="stmt", nth=1),
    Mutant("adoptionkeepsinbox", P, "state.inbox = []", "", mode="stmt", nth=1),
    Mutant("accountnotkept", P, "state.account = identifier", "", mode="stmt"),
    # `markAllUnsynced()` occurs for each store when an account is first taken, then when the zone
    # was found deleted (takeIn, for a fetch and a send alike).
    Mutant("adoptionhistorynotresent", P, "try await history.markAllUnsynced().execute()", "", mode="stmt", nth=0),
    Mutant("adoptionlognotresent", P, "try await log.markAllUnsynced().execute()", "", mode="stmt", nth=0),
    Mutant("zonedeletedhistorynotresent", P, "try await history.markAllUnsynced().execute()", "", mode="stmt", nth=1),
    Mutant("zonedeletedlognotresent", P, "try await log.markAllUnsynced().execute()", "", mode="stmt", nth=1),
    Mutant("zonedeletedignored", A, "fetched.zoneDeleted", "false"),
    # `sent.zoneDeleted` occurs where what a send saved is marked, and where its findings are taken
    # in (Arrival).
    Mutant("sendzonedeletedmarkssent", P, "sent.zoneDeleted", "false"),
    Mutant("sendzonedeletedignored", A, "sent.zoneDeleted", "false"),
    # What waited in the inbox came from the zone that went, and is kept before the marking.
    Mutant("zonedeletedinboxkeptafter", P, "state.inbox = try await keep(arrivals(in: state.inbox))", "", mode="stmt"),

    # What arrives. `try write(state)` occurs when the switch is set, when an account is taken, after
    # the inbox is kept, where what the engine fetched is taken in with its state and system fields
    # (takeIn, for a fetch and a send alike), then after what a send brought is kept.
    # `state.systemFields = [:]` occurs when the account changes under a pass, when an account is
    # first taken, then when the zone was found deleted.
    Mutant("accountchangekeepsfields", P, "state.systemFields = [:]", "", mode="stmt", nth=0),
    Mutant("adoptionkeepsfields", P, "state.systemFields = [:]", "", mode="stmt", nth=1),
    Mutant("zonedeletedkeepsfields", P, "state.systemFields = [:]", "", mode="stmt", nth=2),
    Mutant("adoptionnotwritten", P, "try write(state)", "", mode="stmt", nth=1),
    Mutant("keptnotwritten", P, "try write(state)", "", mode="stmt", nth=2),
    Mutant("fetchnotwritten", P, "try write(state)", "", mode="stmt", nth=3),
    Mutant("sendkeptnotwritten", P, "try write(state)", "", mode="stmt", nth=4),
    Mutant("inboxreplaced", P, "Self.merged(state.inbox, arrival.records)", "arrival.records"),
    Mutant("fetchstatenotkept", P, "arrival.engineState ?? state.engineState", "state.engineState"),
    # `state.inbox = try await keep(inbox)` occurs after the fetch, then after a send brought
    # records.
    Mutant("inboxnotkept", P, "state.inbox = try await keep(inbox)", "", mode="stmt", nth=0),
    Mutant("sendfetchednotkept", P, "state.inbox = try await keep(inbox)", "", mode="stmt", nth=1),
    Mutant("sendbroughtnotkept", P, "!sent.fetched.isEmpty || !changeConflicts.isEmpty", "false"),
    Mutant("sendfetcheddropped", A, "records = sent.fetched + changeConflicts", "records = changeConflicts", mode="stmt"),
    # `arrivals.waiting.append(record)` occurs for a later envelope or a key not held, then for a
    # kind or layout a later version writes.
    Mutant("waitingdropped", P, "arrivals.waiting.append(record)", "", mode="stmt", nth=0),
    Mutant("laterkindwaitingdropped", P, "arrivals.waiting.append(record)", "", mode="stmt", nth=1),
    Mutant("laterenvelopeopened", P, "record.layout <= SyncEnvelope.layout", "true"),
    Mutant("hourlyasreading", P, "kind == .reading ? .reading : .hourly", ".reading"),
    Mutant("readingsnotkept", P, "try await history.receive(arrivals.readings).execute()", "", mode="stmt"),
    Mutant("entriesnotkept", P, "try await log.receive(arrivals.entries).execute()", "", mode="stmt"),
    Mutant("arrivalsnotmerged", P, "byName[record.name] = record", "", mode="stmt"),

    # What goes out.
    Mutant("sendskipped", P, "try await send(&state)", "", mode="stmt"),
    # `Self.batchSize - entries.count` is the hunches' limit, then the start of the readings'.
    Mutant("batchoverfilled", P, "Self.batchSize - entries.count", "Self.batchSize", nth=1),
    Mutant("emptysent", P, "guard !entries.isEmpty || !rules.isEmpty || !readings.isEmpty else { return }", "", mode="stmt"),
    Mutant("sendstatenotkept", A, "sent.state", "Optional<Data>.none"),
    Mutant("readingconflictsunheld", P, "sent.conflicts.map(\\.name).filter { !changingNames.contains($0) }", "[String]()"),
    Mutant("entryconflictsheld", P, "!changingNames.contains($0)", "true"),
    Mutant("readingconflictskeptasentries", P, "sent.conflicts.filter { changingNames.contains($0.name) }", "sent.conflicts"),
    Mutant("entriesnotmarked", P, "try await log.markSynced(entries.filter { held.contains($0.name) }).execute()", "", mode="stmt"),
    Mutant("readingsnotmarked", P, "try await history.markSynced(readings.filter { held.contains($0.name) }).execute()", "", mode="stmt"),
    Mutant("conflictsnotkept", P, "Arrival(sent, changeConflicts: changeConflicts, sentChangingNames: changingNames)",
           "Arrival(sent, changeConflicts: [], sentChangingNames: changingNames)"),
    Mutant("sendfailureignored", P, "throw failure", "", mode="stmt"),
    Mutant("conflictsretriedforever", P, "!retriedConflicts", "true"),
    # `!changeConflicts.isEmpty` occurs where what a send brought is kept, then where a round of
    # conflicts is retried.
    Mutant("conflictsnotretried", P, "!changeConflicts.isEmpty", "false", nth=1),
    Mutant("oneroundonly", P, "held.isEmpty", "true"),
    Mutant("entrysentashourly", P, "cloudRecord(name: entry.name, kind: .entry, hour: entry.hour, keyIdentifier: entry.keyIdentifier, sealed: entry.sealed)",
           "cloudRecord(name: entry.name, kind: .hourly, hour: entry.hour, keyIdentifier: entry.keyIdentifier, sealed: entry.sealed)"),
    # The entries' system fields, kept between launches in the write that takes in what came.
    Mutant("inboxentriesunnamed", P, "arrival.sentChangingNames.union(inbox.entries.map(\\.name))", "arrival.sentChangingNames"),
    Mutant("sententriesunnamed", P, "Set(entries.map(\\.name))", "Set<String>()"),
    Mutant("sententriesnotgiven", A, "self.sentChangingNames = sentChangingNames", "self.sentChangingNames = []", mode="stmt"),
    Mutant("fetchedfieldsnotkept", A, "fetched.systemFields", "[String: Data]()"),
    Mutant("fetcheddeletionsignored", A, "fetched.deletions", "[String]()"),
    Mutant("sentfieldsnotkept", A, "sent.systemFields", "[String: Data]()"),
    Mutant("sentdeletionsignored", A, "sent.deletions", "[String]()"),
    Mutant("keptfieldsnotsent", P, "state.systemFields.filter { changingNames.contains($0.key) }", "[String: Data]()"),
    Mutant("readingfieldskept", P, "changingNames.contains(name)", "true"),
    Mutant("knownentryfieldsnotupdated", P, "systemFields[name] != nil", "false"),
    Mutant("deletedfieldskept", P, "systemFields[name] = nil", "", mode="stmt"),
    Mutant("fieldsnotkept", P, "systemFields[name] = recordFields", "", mode="stmt"),
    Mutant("layoutnotsent", P, "CloudRecord(name: name, layout: SyncEnvelope.layout, keyIdentifier: keyIdentifier, payload: payload)",
           "CloudRecord(name: name, layout: 0, keyIdentifier: keyIdentifier, payload: payload)"),

    # The sync's queue, the status Settings reads and the updates it follows.
    Mutant("statusnotkept", Q, "latest.withLock { $0 = status }", "", mode="stmt"),
    Mutant("statusnottold", Q, "updates.send(status)", "", mode="stmt"),
    Mutant("cancelnotforwarded", Q, "work.cancel()", "", mode="stmt"),
    Mutant("passesoverlap", Q, "queue.enqueue { try await work.execute() }", "work.execute()"),
    Mutant("changenottracked", Q, "inFlight.works[id] = work", "", mode="stmt"),
    Mutant("othersnotstopped", Q, "cancelAll(but: id)", "", mode="stmt"),
    Mutant("changestopsitself", Q, "$0.key != kept", "true"),
    Mutant("offdoesntstop", D, "!enabled", "enabled"),
    Mutant("untouchedignoresaccount", D, "state.enabled && state.account == nil", "state.enabled"),
    Mutant("untouchedignoresoff", D, "state.enabled && state.account == nil", "state.account == nil"),
    Mutant("unreadabletouched", D, "            return true", "            return false", mode="stmt"),

    # What is read.
    Mutant("laterlayoutread", K, "opened.layout <= kind.layout", "true"),
    Mutant("earlierlayoutwaits", K, "opened.layout <= kind.layout", "opened.layout == kind.layout"),
    Mutant("entrylayoutwrong", K, "MigraineLogRecord.layout", "3"),
    Mutant("hourlylayoutwrong", K, "PressureHistoryRecord.Kind.hourly.layout", "PressureHistoryRecord.Kind.reading.layout"),
    Mutant("hourlykindasreading", K, "self = .hourly", "self = .reading", mode="stmt"),

    # The envelope. `bigEndian(UInt32(` occurs for the kind's length, the record's length, then each
    # authenticated field's.
    Mutant("kindnotsealed", V, "Data(opened.kind.utf8)", "Data()"),
    Mutant("kindlayoutnotsealed", V, "bigEndian(Int64(opened.layout))", "bigEndian(Int64(0))"),
    Mutant("hournotsealed", V, "bigEndian(Int64(opened.hour))", "bigEndian(Int64(0))"),
    Mutant("notpadded", V, "(blockSize - plaintext.count % blockSize) % blockSize", "0"),
    Mutant("paddedafullblockover", V, "(blockSize - plaintext.count % blockSize) % blockSize", "blockSize - plaintext.count % blockSize"),
    # `320` occurs in the comment on the block, then as the block's size.
    Mutant("blocktoosmall", V, "320", "256", nth=1),
    Mutant("nameunauthenticated", V, "Data(name.utf8)", "Data()"),
    Mutant("layoutunauthenticated", V, "bigEndian(Int64(layout))", "bigEndian(Int64(0))"),
    Mutant("fieldsunprefixed", V, "data += bigEndian(UInt32(field.count)) + field", "data += field", mode="stmt"),
    Mutant("labelchanged", V, 'Data("CloudSync record".utf8)', 'Data("CloudSync".utf8)'),
    Mutant("shortpayloadread", V, "data.count - offset >= count", "true"),
    Mutant("integermisread", V, "$0 << 8 | Value($1)", "$0 << 4 | Value($1)"),
    Mutant("sealedlengthignored", V, "Int(sealedLength)", "Int(sealedLength) + 1"),

    # CloudKit's errors. `self = .cancelled` occurs for a task's cancellation, then for CloudKit's.
    Mutant("syncerrornotkept", E, "self = error", "self = .failure", mode="stmt"),
    Mutant("taskcancellationasfailure", E, "self = .cancelled", "self = .failure", mode="stmt", nth=0),
    Mutant("networkasfailure", E, "self = .networkFailure", "self = .failure", mode="stmt"),
    Mutant("quotaasfailure", E, "self = .quotaExceeded", "self = .failure", mode="stmt"),
    Mutant("notauthenticatedasfailure", E, "self = .notAuthenticated", "self = .failure", mode="stmt"),
    Mutant("temporarilyunavailableasnotauthenticated", E, "self = .accountTemporarilyUnavailable", "self = .notAuthenticated", mode="stmt"),
    Mutant("operationcancelledasfailure", E, "self = .cancelled", "self = .failure", mode="stmt", nth=1),
    Mutant("partialasfailure", E, "Self.mostTelling(Array((error.partialErrorsByItemID ?? [:]).values)) ?? .failure", ".failure"),
    Mutant("batchfailuretelling", E, "($0 as? CKError)?.code != .batchRequestFailed", "true"),

    # CloudKit's records.
    Mutant("othertyperead", C, "record.recordType == Self.recordType", "true"),
    Mutant("layoutnotwritten", C, 'record["layout"] = Int64(layout)', "", mode="stmt"),
    Mutant("keynotwritten", C, 'record["keyIdentifier"] = keyIdentifier', "", mode="stmt"),
    Mutant("payloadnotwritten", C, 'record["payload"] = payload', "", mode="stmt"),
    Mutant("systemfieldsignored", C, "systemFields.flatMap(Self.record(fromSystemFields:))", "Optional<CKRecord>.none"),
    Mutant("recordnamelost", C, "CKRecord.ID(recordName: name, zoneID: zone)", 'CKRecord.ID(recordName: "record", zoneID: zone)'),
    Mutant("othertypesystemfields", C, "record.recordType == recordType", "true"),

    # What the engine's events leave. `guard isCurrent(engine) else { return }` occurs for a state
    # update, an account change, fetched deletions, then fetched records; `fetched = [:]` where a
    # fetch takes them, then where a send does.
    Mutant("stalestatekept", G, "guard isCurrent(engine) else { return }", "", mode="stmt", nth=0),
    Mutant("staleaccountchangekept", G, "guard isCurrent(engine) else { return }", "", mode="stmt", nth=1),
    Mutant("staledeletionkept", G, "guard isCurrent(engine) else { return }", "", mode="stmt", nth=2),
    Mutant("stalefetchkept", G, "guard isCurrent(engine) else { return }", "", mode="stmt", nth=3),
    Mutant("stalezonedeletionkept", G, "guard isCurrent(engine) else { return false }", "", mode="stmt"),
    Mutant("everyenginecurrent", G, "self.engine === engine", "true"),
    Mutant("statenotupdated", G, "self.state = state", "", mode="stmt"),
    Mutant("accountchangekeepsevents", G, "self = SyncEngineEvents(engine: engine)", "", mode="stmt"),
    Mutant("zonedeletionforgotten", G, "zoneDeleted = true", "", mode="stmt"),
    Mutant("fetchedsystemfieldslost", G, "learn(fetchedRecord.systemFields, of: fetchedRecord.name)", "", mode="stmt"),
    # The system fields learned and lost. `learn(systemFields, of: name)` and `outgoing[name] = nil`
    # occur for a save, then a conflict; `learnedSystemFields = [:]` and `deletions = []` where a
    # deleted zone forgets them, where a fetch takes them, then where a send does;
    # `deletions.sorted()` where a fetch hands them back, then a send. Not planted: the argument
    # `systemFields: learnedSystemFields` of each hand-back, as an expression mutant of the bare
    # value matches every use of the name; `learnednottold` plants the same bug for both, as nothing
    # learned is then handed back.
    Mutant("knownfieldsnotsent", G, "systemFields[record.name] = known[record.name]", "", mode="stmt"),
    Mutant("knownfieldsoverlearned", G, "systemFields[record.name] == nil", "true"),
    Mutant("notgivenforsend", G, "outgoing[record.name] = record", "", mode="stmt"),
    Mutant("savedfieldsnotlearned", G, "learn(systemFields, of: name)", "", mode="stmt", nth=0),
    Mutant("conflictfieldsnotlearned", G, "learn(systemFields, of: name)", "", mode="stmt", nth=1),
    Mutant("savedstaysoutgoing", G, "outgoing[name] = nil", "", mode="stmt", nth=0),
    Mutant("conflictstaysoutgoing", G, "outgoing[name] = nil", "", mode="stmt", nth=1),
    Mutant("savednottold", G, "saved.append(name)", "", mode="stmt"),
    Mutant("conflictnottold", G, "conflicts[name] = record", "", mode="stmt"),
    Mutant("unheldfieldskept", G, "systemFields[name] = nil", "", mode="stmt"),
    Mutant("unheldlearnedkept", G, "learnedSystemFields[name] = nil", "", mode="stmt"),
    Mutant("unheldnottold", G, "deletions.insert(name)", "", mode="stmt"),
    Mutant("relearnedstaysdeleted", G, "deletions.remove(name)", "", mode="stmt"),
    Mutant("learnednottold", G, "learnedSystemFields[name] = systemFields", "", mode="stmt"),
    Mutant("zonedeletionkeepslearned", G, "learnedSystemFields = [:]", "", mode="stmt", nth=0),
    Mutant("zonedeletionkeepsdeletions", G, "deletions = []", "", mode="stmt", nth=0),
    Mutant("fetchlearnednotcleared", G, "learnedSystemFields = [:]", "", mode="stmt", nth=1),
    Mutant("fetchdeletionsnotcleared", G, "deletions = []", "", mode="stmt", nth=1),
    Mutant("sendlearnednotcleared", G, "learnedSystemFields = [:]", "", mode="stmt", nth=2),
    Mutant("senddeletionsnotcleared", G, "deletions = []", "", mode="stmt", nth=2),
    Mutant("fetchdeletionsnottold", G, "deletions.sorted()", "[String]()", nth=0),
    Mutant("senddeletionsnottold", G, "deletions.sorted()", "[String]()", nth=1),
    Mutant("fetchedrecordlost", G, "fetched[record.name] = record", "", mode="stmt"),
    # `fetched = [:]` occurs when the zone is deleted, where a fetch takes it, then where a send
    # does.
    Mutant("zonedeletionkeepsfetched", G, "fetched = [:]", "", mode="stmt", nth=0),
    Mutant("fetchnotcleared", G, "fetched = [:]", "", mode="stmt", nth=1),
    Mutant("sendfetchnotcleared", G, "fetched = [:]", "", mode="stmt", nth=2),
    # `fetched.keys.sorted().compactMap { fetched[$0] }` occurs where a fetch takes them, then a send.
    Mutant("sendfetchednothandedback", G, "fetched.keys.sorted().compactMap { fetched[$0] }", "[CloudRecord]()", nth=1),
    Mutant("failedsenddropsfetched", G, "throw failures[0]", "fetched = [:]\n            throw failures[0]", mode="stmt"),
    Mutant("accountchangenotthrown", G, "guard !accountChanged else { throw .accountChanged }", "", mode="stmt", nth=0),
    Mutant("sendaccountchangenotthrown", G, "guard !accountChanged else { throw .accountChanged }", "", mode="stmt", nth=1),

    # The state file.
    Mutant("earlierstatefails", "SyncState.swift", "systemFields = try container.decodeIfPresent([String: Data].self, forKey: .systemFields) ?? [:]",
           "systemFields = try container.decode([String: Data].self, forKey: .systemFields)", mode="stmt"),
    Mutant("missingfilethrows", F, "guard FileManager.default.fileExists(atPath: url.path) else { return nil }", "", mode="stmt"),
    Mutant("unreadablenil", F, "throw .cannotRead", "return nil", mode="stmt"),
    Mutant("directorynotmade", F, "try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)",
           "", mode="stmt"),
    Mutant("writefailurequiet", F, "throw .cannotWrite", "", mode="stmt"),
    Mutant("memorynotwritten", F, "self.data.withLock { $0 = data }", "", mode="stmt"),
    # MT-88: the person's hunches, synced as entries are.
    Mutant("hunchesnotkept", P, "try await hunches.receive(arrivals.hunches).execute()", "", mode="stmt"),
    Mutant("hunchesnotsent", P, "rules.map(cloudRecord)", "[CloudRecord]()"),
    Mutant("hunchesnotmarked", P, "try await hunches.markSynced(rules.filter { held.contains($0.name) }).execute()", "", mode="stmt"),
    Mutant("hunchesnotsentforaccount", P, "try await hunches.markAllUnsynced().execute()", "", nth=0, mode="stmt"),
    Mutant("hunchesnotsenttozone", P, "try await hunches.markAllUnsynced().execute()", "", nth=1, mode="stmt"),
    Mutant("hunchconflictasreading", P, "rules.map(\\.name)", "[String]()"),
    Mutant("hunchfetchedfieldsdropped", P, "inbox.hunches.map(\\.name)", "[String]()"),
    Mutant("hunchlayoutlater", K, "HunchRecord.layout", "HunchRecord.layout + 1"),
    # MT-92: what a pass took from the engine and didn't take in waits for the next pass of the
    # launch. `unkept.removeAll()` occurs when the account changes under a pass, then when an
    # account is first taken (which turning the sync off and on leads to).
    Mutant("arrivalnotunkept", P, "unkept.append(arrival)", "", mode="stmt"),
    Mutant("unkeptnotreplayed", P, "inbox = try await take(next, into: &state)", "inbox = try await take(arrival, into: &state)"),
    Mutant("unkeptlaterdropped", P, "unkept.removeFirst()", "unkept.removeAll()", mode="stmt"),
    Mutant("accountchangekeepsunkept", P, "unkept.removeAll()", "", mode="stmt", nth=0),
    Mutant("adoptionkeepsunkept", P, "unkept.removeAll()", "", mode="stmt", nth=1),
    Mutant("unkeptnewestfirst", U, "$0.append(arrival)", "$0.insert(arrival, at: 0)"),

    # What a log line says of a CloudKit error (CloudKitErrorDescription.swift, the same file in
    # KeySharing): codes, names and counts.
    Mutant("partialitemsdropped", X, "error.code == .partialFailure", "false"),
    Mutant("emptyitemslisted", X, "!items.isEmpty", "true"),
    Mutant("morecodeslisted", X, "kinds.prefix(itemCodesListed)", "kinds.prefix(itemCodesListed + 1)"),
    Mutant("zeromorelisted", X, "others > 0", "others >= 0"),
    Mutant("fewestfirst", X, "$0.value > $1.value", "$0.value < $1.value"),
    Mutant("tiesreversed", X, "$0.key < $1.key", "$0.key > $1.key"),
    Mutant("othererrorwords", X, 'return "\\(error.domain) \\(error.code)"', "return error.localizedDescription", mode="stmt"),
    Mutant("itemasdomain", X, "(error as? CKError).map { codeAndName(of: $0.code) } ?? domainAndCode(of: error)", "domainAndCode(of: error)"),
    Mutant("codenamewrong", X, '"serverRejectedRequest"', '"failure"'),
    # The fallback name alone, an expression of its own (the first "unknown"; the second is a comment).
    Mutant("unknownunnamed", X, '"unknown"', '""', nth=0),
    # The words alone (the second "no errors"; the first is the doc comment's).
    Mutant("noitemsblank", X, '"no errors"', '""', nth=1),
]
