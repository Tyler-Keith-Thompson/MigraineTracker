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
# Known equivalent mutants (they survive by design): entryconflictsheld. An entry iCloud answered
# with its own version is marked held, then kept through the log's receive, which marks it held or
# not by which version wins (the last writer), so the mark before it is overwritten either way.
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
    Mutant("zonedeletedignored", P, "fetched.zoneDeleted", "false"),
    # `sent.zoneDeleted` occurs where a send's findings are taken in, then where what it saved is
    # marked.
    Mutant("sendzonedeletedignored", P, "sent.zoneDeleted", "false", nth=0),
    Mutant("sendzonedeletedmarkssent", P, "sent.zoneDeleted", "false", nth=1),

    # What arrives. `try write(state)` occurs when the switch is set, when an account is taken, after
    # the inbox is kept, where what the engine fetched is taken in with its state (takeIn, for a
    # fetch and a send alike), after what a send fetched is kept, then after conflicts are set aside.
    Mutant("adoptionnotwritten", P, "try write(state)", "", mode="stmt", nth=1),
    Mutant("keptnotwritten", P, "try write(state)", "", mode="stmt", nth=2),
    Mutant("fetchnotwritten", P, "try write(state)", "", mode="stmt", nth=3),
    Mutant("sendkeptnotwritten", P, "try write(state)", "", mode="stmt", nth=4),
    Mutant("conflictsnotwritten", P, "try write(state)", "", mode="stmt", nth=5),
    Mutant("inboxreplaced", P, "Self.merged(state.inbox, records)", "records"),
    Mutant("fetchstatenotkept", P, "engineState ?? state.engineState", "state.engineState"),
    # `state.inbox = try await keep(state.inbox)` occurs after the fetch, then after a send fetched.
    Mutant("inboxnotkept", P, "state.inbox = try await keep(state.inbox)", "", mode="stmt", nth=0),
    Mutant("sendfetchednotkept", P, "state.inbox = try await keep(state.inbox)", "", mode="stmt", nth=1),
    Mutant("sendfetcheddropped", P, "sent.fetched", "[CloudRecord]()", nth=0),
    # `waiting.append(record)` occurs for a later envelope or a key not held, then for a kind or
    # layout a later version writes.
    Mutant("waitingdropped", P, "waiting.append(record)", "", mode="stmt", nth=0),
    Mutant("laterkindwaitingdropped", P, "waiting.append(record)", "", mode="stmt", nth=1),
    Mutant("laterenvelopeopened", P, "record.layout <= SyncEnvelope.layout", "true"),
    Mutant("hourlyasreading", P, "kind == .reading ? .reading : .hourly", ".reading"),
    Mutant("readingsnotkept", P, "try await history.receive(readings).execute()", "", mode="stmt"),
    Mutant("entriesnotkept", P, "try await log.receive(entries).execute()", "", mode="stmt"),
    Mutant("arrivalsnotmerged", P, "byName[record.name] = record", "", mode="stmt"),

    # What goes out.
    Mutant("sendskipped", P, "try await send(&state)", "", mode="stmt"),
    Mutant("batchoverfilled", P, "Self.batchSize - entries.count", "Self.batchSize"),
    Mutant("emptysent", P, "guard !entries.isEmpty || !readings.isEmpty else { return }", "", mode="stmt"),
    Mutant("sendstatenotkept", P, "sent.state", "Optional<Data>.none"),
    Mutant("readingconflictsunheld", P, "sent.conflicts.map(\\.name).filter { !entryNames.contains($0) }", "[String]()"),
    Mutant("entryconflictsheld", P, "!entryNames.contains($0)", "true"),
    Mutant("readingconflictskeptasentries", P, "sent.conflicts.filter { entryNames.contains($0.name) }", "sent.conflicts"),
    Mutant("entriesnotmarked", P, "try await log.markSynced(entries.filter { held.contains($0.name) }).execute()", "", mode="stmt"),
    Mutant("readingsnotmarked", P, "try await history.markSynced(readings.filter { held.contains($0.name) }).execute()", "", mode="stmt"),
    Mutant("conflictsnotkept", P, "try await keep(entryConflicts)", "[CloudRecord]()"),
    Mutant("conflictswaitingdropped", P, "state.inbox = Self.merged(state.inbox, waiting)", "", mode="stmt"),
    Mutant("sendfailureignored", P, "throw failure", "", mode="stmt"),
    Mutant("conflictsretriedforever", P, "!retriedConflicts", "true"),
    Mutant("conflictsnotretried", P, "!entryConflicts.isEmpty", "false"),
    Mutant("oneroundonly", P, "held.isEmpty", "true"),
    Mutant("entrysentashourly", P, "cloudRecord(name: entry.name, kind: .entry, hour: entry.hour, keyIdentifier: entry.keyIdentifier, sealed: entry.sealed)",
           "cloudRecord(name: entry.name, kind: .hourly, hour: entry.hour, keyIdentifier: entry.keyIdentifier, sealed: entry.sealed)"),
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
    # update, an account change, then fetched records; `fetched = [:]` where a fetch takes them,
    # then where a send does.
    Mutant("stalestatekept", G, "guard isCurrent(engine) else { return }", "", mode="stmt", nth=0),
    Mutant("staleaccountchangekept", G, "guard isCurrent(engine) else { return }", "", mode="stmt", nth=1),
    Mutant("stalefetchkept", G, "guard isCurrent(engine) else { return }", "", mode="stmt", nth=2),
    Mutant("stalezonedeletionkept", G, "guard isCurrent(engine) else { return false }", "", mode="stmt"),
    Mutant("everyenginecurrent", G, "self.engine === engine", "true"),
    Mutant("statenotupdated", G, "self.state = state", "", mode="stmt"),
    Mutant("accountchangekeepsevents", G, "self = SyncEngineEvents(engine: engine)", "", mode="stmt"),
    Mutant("zonedeletionforgotten", G, "zoneDeleted = true", "", mode="stmt"),
    Mutant("fetchedsystemfieldslost", G, "systemFields[fetchedRecord.name] = fetchedRecord.systemFields", "", mode="stmt"),
    Mutant("fetchedrecordlost", G, "fetched[record.name] = record", "", mode="stmt"),
    Mutant("fetchnotcleared", G, "fetched = [:]", "", mode="stmt", nth=0),
    Mutant("sendfetchnotcleared", G, "fetched = [:]", "", mode="stmt", nth=1),
    # `fetched.keys.sorted().compactMap { fetched[$0] }` occurs where a fetch takes them, then a send.
    Mutant("sendfetchednothandedback", G, "fetched.keys.sorted().compactMap { fetched[$0] }", "[CloudRecord]()", nth=1),
    Mutant("failedsenddropsfetched", G, "throw failures[0]", "fetched = [:]\n            throw failures[0]", mode="stmt"),
    Mutant("accountchangenotthrown", G, "guard !accountChanged else { throw .accountChanged }", "", mode="stmt", nth=0),
    Mutant("sendaccountchangenotthrown", G, "guard !accountChanged else { throw .accountChanged }", "", mode="stmt", nth=1),

    # The state file.
    Mutant("missingfilethrows", F, "guard FileManager.default.fileExists(atPath: url.path) else { return nil }", "", mode="stmt"),
    Mutant("unreadablenil", F, "throw .cannotRead", "return nil", mode="stmt"),
    Mutant("directorynotmade", F, "try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)",
           "", mode="stmt"),
    Mutant("writefailurequiet", F, "throw .cannotWrite", "", mode="stmt"),
    Mutant("memorynotwritten", F, "self.data.withLock { $0 = data }", "", mode="stmt"),
]
