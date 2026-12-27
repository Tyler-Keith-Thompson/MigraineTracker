# Planted bugs for MigraineLog; run with `just mutate MigraineLog`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/MigraineLog/<file>
# (or `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression.
# Every mutant must be caught; one that survives needs a test, or a note here saying why it is
# equivalent to the original.
#
# Known equivalent mutants (they survive by design): updatetriggersnorollback, entrykeyunchecked and
# remotekeyignored (below). The trigger update's
# own rollback runs after save() failed, which has rolled back already, or after sealing a copy again
# failed, which only a broken random source causes (see the `.cannotSave` below); it is there so a
# second copy that failed to seal can't leave the first one changed in the context.
#
# entrykeyunchecked, too: the actor opens each entry with the key the entry names (key(of:)), so the
# entry's own check that the key it is given is the one it names can't fail through any caller. It
# stays as the entry's guard should another caller pass it a key.
#
# The file store's `.cached` scope isn't planted: a second store over the same file reads what the
# first saved, so no test can tell one ModelContainer per file from one per resolution; the scope
# saves a second SQLite connection.
#
# Not planted: EphemeralDataKey handing out a new key on each call. The handle asks for a key once,
# when it opens, and keeps the model actor that holds it, so no caller can tell.
#
# Not planted: the `.cannotSave` thrown when sealing an entry fails, on append or when its triggers
# are sealed again in place. An entry's plaintext is a
# fixed layout of bytes, always made, and AES-GCM seals under a 256-bit key with a random nonce only
# fail on a broken random source.
#
# Not planted: the `.cannotOpenStore` thrown when the store opens but its first record can't be
# fetched. It needs SQLite to fail between two calls that just succeeded, which no test can arrange
# without a hook added for tests.
#
# Not planted: the logging in each catch, and the file-protection failures, which only log (a file
# system without protection classes keeps the store working rather than refusing it).
#
# Not planted: the nil severity for a code this version doesn't know. The message is authenticated
# and only this version's writer makes one, with a severity of 0 to 3. The layout, length, flag,
# kind, location and name guards are planted: the kind tests seal laid-out bytes of their own under
# the store's key, as layout 1's writer and a damaged writer would have.
#
# Not planted: the `.background` the receive opens the store for. openpurposeasperson plants the
# same bug where the key is asked for, and
# receivingOnANewLogWhileTheGateIsHeldMakesNoKeyAndThrowsDataKeyUnavailable catches it.
#
# Not planted: EphemeralDataKey's heldDataKey() giving nil. An in-memory store that holds no entry
# then answers every read as empty without opening, as it does opened, and the first write opens it
# under the same key, so no caller can tell.
#
# The predicate inside #Predicate can't hold a mutant switch, so the hour range's ends are mutated
# where they are computed instead.
#
# Not planted: a tombstone's identifier, start and time. Nothing reads them: a tombstone holds no
# entry, the sync merges records by name, and a tombstone wins over any entry, so two tombstones of
# one entry come to the same. Its zeroed kind and triggers aren't planted either: no read opens
# them, and the zeros keep a tombstone from saying what was deleted, which only its plaintext shows.
#
# Not planted: the append keeping the entry when the hour can't be fetched, which needs SQLite to
# fail between the open and the save, both of which must succeed for the entry to be kept.
#
# Not planted: the removal's own rollback, which runs only when sealing a tombstone fails after
# another was sealed, which only a broken random source causes (as for the `.cannotSave` above).
#
# Not planted: the append's time. The log keeps an entry once, so its first version is only ever
# compared with a later change or a tombstone, whose times are planted (updatetriggersdatedepoch,
# and the tombstone mutants).
#
# Not planted: a record's new name on append, and the hour a version that arrives is filed in. A
# record without a name is named before it goes out (unnamedsentunnamed), and every version of one
# name is filed in the same hour, as nothing changes an entry's start.
#
# remotekeyignored: a record keeps the key it was first sealed under through every change (each change
# seals it again with key(of:)), so every version of one name names the same key, and copying it
# changes nothing.
#
# MigraineLog.pins.json beside this file names the tests that caught each mutant; `just mutate`
# writes it, and it is committed. LIMIT, when set, is how many seconds a bundle may run under a
# mutant before it counts as caught (120 by default).

# Not planted in RecordsUnderMissingKeys: dropping `seen.append(identifier)`, which loops forever on
# the first key found, a hang no time limit can end in a synchronous actor call; the fetch failures
# (`.cannotFetch`, `.cannotSave`) and the rollback after a failed save, which need SQLite to fail
# between two calls that just succeeded; and removeRecordsUnderMissingKeys's return after the model
# actor's removal when the store is open already, as opening it again over the same container under
# the same key leaves it as it was; and dropping the save after the batch deletes, which survives:
# SwiftData's batch delete reaches the store without it in practice, though its documentation says
# it takes effect at the next save, which the code follows. The saves after
# removeAll's batch deletes are not planted for the same reason.
#
TESTS = ["MigraineLogTests"]

P = "PainKind.swift"
N = "PainName.swift"
C = "PainKind+Codable.swift"
D = "PainKind+Words.swift"
G = "PainKind+Category.swift"
M = "MainPainKindPreference.swift"
E = "MigraineEntry.swift"

S = "MigraineLogStore.swift"
T = "MigraineLogStorage.swift"
A = "MigraineLogModelActor.swift"
H = "MigraineLogModelActorHandle.swift"
R = "SealedMigraineEntry.swift"
K = "MigraineLogDataKeySource.swift"
F = "FileProtection.swift"
W = "WallClock.swift"
V = "MigraineLogModelActor+RemoveAll.swift"
Q = "PainKindFilter.swift"
Y = "Triggers.swift"
Z = "TriggerName.swift"
X = "Trigger+Words.swift"
B = "SealedMigraineEntry+Triggers.swift"
AP = "MigraineLogModelActor+Append.swift"
U = "MigraineLogModelActor+Triggers.swift"
ST = "MigraineLogModelActor+Start.swift"
KD = "MigraineLogModelActor+Kind.swift"
PK = "SealedMigraineEntry+PainKind.swift"
J = "MigraineLogModelActor+Sync.swift"
L = "LastWriterWins.swift"
MK = "RecordsUnderMissingKeys.swift"
RL = "RepeatLookup.swift"

# The append's, the removal's and the trigger update's work, which their eager mutants run at once.
APPEND_WORK = """DeferredTask {
            defer { changes.advance() }
            try await handle.modelActor(for: .personLogged).append(entry)
        }"""
REMOVE_WORK = """DeferredTask {
            defer { changes.advance() }
            // An empty log, with no key to open it, holds no entry to remove.
            guard let modelActor = try await handle.modelActorWithoutMakingAKey() else { throw MigraineLogError.entryNotFound }
            try await modelActor.remove(entry)
        }"""
# The guard before removeAll(), markSynced(_:) and markAllUnsynced(), which a store holding nothing,
# with no key held, ends at.
NO_KEY_GUARD = "guard let modelActor = try await handle.modelActorWithoutMakingAKey() else { return }"
START_WORK = """DeferredTask {
            defer { changes.advance() }
            guard let modelActor = try await handle.modelActorWithoutMakingAKey() else { throw MigraineLogError.entryNotFound }
            try await modelActor.updateStart(of: entry, to: start)
        }"""
KIND_WORK = """DeferredTask {
            defer { changes.advance() }
            guard let modelActor = try await handle.modelActorWithoutMakingAKey() else { throw MigraineLogError.entryNotFound }
            try await modelActor.updateKind(of: entry, to: kind)
        }"""
TRIGGERS_WORK = """DeferredTask {
            defer { changes.advance() }
            guard let modelActor = try await handle.modelActorWithoutMakingAKey() else { throw MigraineLogError.entryNotFound }
            try await modelActor.updateTriggers(of: entry, to: triggers)
        }"""
# How an append tells whether a record filed in the entry's hour holds the entry already.
HELD = "(try? record.opened(with: key(of: record)).id) == entry.id"

MUTANTS = [
    # The store and how it is kept.
    Mutant("defaultnotcached", S, ".cached", "Scope.unique as Scope", nth=0),
    # An eager append: it starts keeping the entry as soon as the work is made, and again when the
    # work is executed.
    Mutant("appendeager", S, "return " + APPEND_WORK, "let work = " + APPEND_WORK + "\nwork.run()\nreturn work", mode="stmt"),
    # The mutant before this one writes the append into its new text, so this one's `old` is the
    # second occurrence.
    Mutant("appendskipped", S, "try await handle.modelActor(for: .personLogged).append(entry)", "_ = try await handle.modelActor(for: .personLogged)",
           mode="stmt", nth=1),
    # The two mutants before this one copy the append's `.personLogged` twice ahead of it, so this
    # one's is the third.
    Mutant("appendwaitsongate", S, ".personLogged", ".background", nth=2),
    # As for the append: an eager removal, then one that never reaches the model actor.
    Mutant("removeeager", S, "return " + REMOVE_WORK, "let work = " + REMOVE_WORK + "\nwork.run()\nreturn work", mode="stmt"),
    # The mutant before this one writes the removal into its new text, so this one's `old` is the
    # second occurrence.
    Mutant("removeskipped", S, "try await modelActor.remove(entry)", "_ = modelActor", mode="stmt", nth=1),
    Mutant("entriesempty", S,
           "return DeferredTask { try await handle.modelActorWithoutMakingAKey()?.entries(in: interval) ?? [] }",
           "return DeferredTask { [MigraineEntry]() }",
           mode="stmt"),
    # Whole statements, as the store's initializer takes `some` source, which a ternary between two
    # sources' types can't give it; each factory's closure then ends in an `if` expression.
    Mutant("defaultaskskeychain", S,
           "_MigraineLogStore(.inMemory, dataKeys: EphemeralDataKey()) as MigraineLogStore",
           "_MigraineLogStore(.inMemory, dataKeys: KeychainDataKey()) as MigraineLogStore",
           mode="stmt"),
    Mutant("filekeyephemeral", S,
           "_MigraineLogStore(.file(url), dataKeys: KeychainDataKey()) as MigraineLogStore",
           "_MigraineLogStore(.file(url), dataKeys: EphemeralDataKey()) as MigraineLogStore",
           mode="stmt"),
    Mutant("defaultondisk", T,
           'ModelConfiguration("MigraineLog", isStoredInMemoryOnly: true, cloudKitDatabase: .none)',
           'ModelConfiguration("MigraineLog", url: FileManager.default.temporaryDirectory.appending(path: "Mutant.store"), cloudKitDatabase: .none)'),
    Mutant("fileinmemory", T,
           'ModelConfiguration("MigraineLog", url: url, cloudKitDatabase: .none)',
           'ModelConfiguration("MigraineLog", isStoredInMemoryOnly: true, cloudKitDatabase: .none)'),

    # Opening the store.
    Mutant("modelactornotkept", H, "state = .opened(modelActor)", "", mode="stmt", nth=0),
    Mutant("permanentfailureforgotten", H, "state = .failed(error)", "", mode="stmt"),
    # `true` occurs four times in the handle's file: the sealed entries a read without making a key
    # tells of, then once for each failure that lasts, in the order missingDataKey, wrongDataKey,
    # cannotUnwrapDataKey; each mutant before keeps its `old` in its else branch and writes a `false`
    # before it, so the count of `true`s doesn't move.
    Mutant("missingkeyforgotten", H, "true", "false", nth=1),
    Mutant("wrongkeyforgotten", H, "true", "false", nth=2),
    Mutant("unwrapfailureforgotten", H, "true", "false", nth=3),
    # The three before this one write a `false` each, so the transient failures' is the fourth.
    Mutant("transientremembered", H, "false", "true", nth=3),
    Mutant("directorynotprotected", H, "url.protectDirectory()", "", mode="stmt"),
    Mutant("openfailureasfetch", H, "throw .cannotOpenStore", "throw .cannotFetch", mode="stmt", nth=0),
    Mutant("filesnotprotected", H, "url.protectStoreFiles()", "", mode="stmt"),
    Mutant("backupnotexcluded", H, "url.excludeStoreFilesFromBackup()", "", mode="stmt"),
    Mutant("recordsunnoticed", H, "first != nil", "false"),
    # Reading without making a key: the store opened for a read is kept too; a store holding sealed
    # entries still needs the key kept, never a new one, and throws without it; one holding none
    # opens only under a key held, and gives nothing otherwise. `state = .opened(modelActor)` occurs
    # first in modelActor(for:); `store.holdsEntries` first in its key.
    Mutant("readmodelactornotkept", H, "state = .opened(modelActor)", "", mode="stmt", nth=1),
    Mutant("readsealedasempty", H, "store.holdsEntries", "false", nth=1),
    # The four mutants before the handle's other `true`s keep it the first.
    Mutant("readsealedmakeskey", H, "true", "false", nth=0),
    Mutant("reademptymakeskey", H, "dataKeys.heldDataKey()", "dataKeys.dataKey(sealedEntriesExist: false, for: .background)"),
    # `return nil` occurs first where no key is held.
    Mutant("reademptythrows", H, "return nil", "throw .dataKeyUnavailable", mode="stmt", nth=0),
    Mutant("keyidentifierunchecked", H, "first.keyIdentifier != dataKey.identifier", "false"),
    # Not `.none`: macOS keeps a file asked for `.none` at completeUntilFirstUserAuthentication, so
    # the tests, which run on the Mac, couldn't tell.
    Mutant("weakerprotection", F, "FileProtectionType.completeUntilFirstUserAuthentication", "FileProtectionType.completeUnlessOpen"),
    Mutant("backedup", F, "values.isExcludedFromBackup = true", "values.isExcludedFromBackup = false", mode="stmt"),
    Mutant("walandshmforgotten", F, '["", "-wal", "-shm"]', '[""]'),

    # The data key.
    # `throw MigraineLogError(error)` occurs three times: reading the key again after the other store
    # made it failed, making a key failed, then reading one failed.
    Mutant("makefailureasmissing", K, "throw MigraineLogError(error)", "throw .missingDataKey", mode="stmt", nth=1),
    # The mutant before this one keeps its `old` in its else branch, so the read's is still the third.
    Mutant("readfailureasmissing", K, "throw MigraineLogError(error)", "throw .missingDataKey", mode="stmt", nth=2),
    Mutant("unwrapasunavailable", K, "self = .cannotUnwrapDataKey", "self = .dataKeyUnavailable", mode="stmt"),
    # The mutant before this one writes a `self = .dataKeyUnavailable` ahead of the other cases'.
    Mutant("unavailableasunwrap", K, "self = .dataKeyUnavailable", "self = .cannotUnwrapDataKey", mode="stmt", nth=1),
    Mutant("missingwithentriesmakes", K, "!sealedEntriesExist", "false"),
    # The two before this one write a `throw .missingDataKey` each after the guard's.
    Mutant("missingasunavailable", K, "throw .missingDataKey", "throw .dataKeyUnavailable", mode="stmt", nth=0),
    Mutant("madekeynotkept", K, "return try dataKeyStore.makeDataKey(for: purpose)", "return DataKey()", mode="stmt"),
    # What the store is opened for decides whether a held creation gate lets it make the key: an
    # entry the person logs does, a read or any other change doesn't.
    # `purpose` in order: the protocol's parameter doc and declaration, the ephemeral key's and the
    # Keychain key's parameters, then the make's argument.
    Mutant("purposeignored", K, "purpose", "DataKeyCreationGate.Purpose.background", nth=4),
    # `purpose` in order: modelActor(for:)'s parameter doc and declaration, then the key's argument;
    # the mutant before this one keeps it in its else branch.
    Mutant("openpurposeignored", H, "purpose", "DataKeyCreationGate.Purpose.background", nth=2),
    Mutant("openpurposeasperson", H, "purpose", "DataKeyCreationGate.Purpose.personLogged", nth=2),
    # The key the other store made between the read and the make isn't read again, so the first save
    # fails as unavailable. `return try dataKeyStore.dataKey()` occurs first for the first read.
    Mutant("madeelsewherenotread", K, "return try dataKeyStore.dataKey()", "throw DataKeyError.alreadyExists",
           mode="stmt", nth=1),
    # The mutants before this one keep every `throw MigraineLogError(error)` in their else branches, so the
    # read again's is still the first.
    Mutant("rereadfailureasmissing", K, "throw MigraineLogError(error)", "throw .missingDataKey", mode="stmt", nth=0),
    # The key held, never made: none kept is nil, a key that can't be read throws as ever, and the
    # one kept is the one given. `throw MigraineLogError(error)` occurs a fifth time there, and
    # `return try dataKeyStore.dataKey()` a third.
    Mutant("heldmissingasunavailable", K, "return nil", "throw .dataKeyUnavailable", mode="stmt"),
    Mutant("heldfailureasnone", K, "throw MigraineLogError(error)", "return nil", mode="stmt", nth=4),
    Mutant("heldkeynotkept", K, "return try dataKeyStore.dataKey()", "return DataKey()", mode="stmt", nth=2),

    # Sealing and opening an entry.
    # First of this file's: a later one's switch, `__mutant(35)`, would hold the first "35".
    Mutant("layoutonelengthwrong", R, "35", "36", nth=0),
    Mutant("hourroundedup", R, "(date.timeIntervalSince1970 / 3_600).rounded(.down)", "(date.timeIntervalSince1970 / 3_600).rounded(.up)"),
    Mutant("nanunclamped", R, "if hours.isNaN { return 0 }", "", mode="stmt"),
    Mutant("infinityunclamped", R, "if hours >= Double(Int.max) { return .max }", "", mode="stmt"),
    Mutant("minusinfinityunclamped", R, "if hours <= Double(Int.min) { return .min }", "", mode="stmt"),
    Mutant("hournotkept", R, "self.hour = hour", "", mode="stmt"),
    Mutant("keyidentifiernotkept", R, "keyIdentifier = dataKey.identifier", "", mode="stmt"),
    Mutant("entrykeyunchecked", R, "keyIdentifier == dataKey.identifier", "true"),
    # `throw .damagedEntry` occurs first where a sealed entry fails to open.
    Mutant("damagedaswrongkey", R, "throw .damagedEntry", "throw .wrongDataKey", mode="stmt", nth=0),
    Mutant("hourunauthenticated", R,
           "Data([UInt8(Data.authenticationLabel.count)]) + Data.authenticationLabel + Int64(hour).bigEndianBytes",
           "Data([UInt8(Data.authenticationLabel.count)]) + Data.authenticationLabel"),
    Mutant("labellengthunprefixed", R,
           "Data([UInt8(Data.authenticationLabel.count)]) + Data.authenticationLabel + Int64(hour).bigEndianBytes",
           "Data.authenticationLabel + Int64(hour).bigEndianBytes"),
    Mutant("labelchanged", R, 'Data("SealedMigraineEntry".utf8)', 'Data("SealedPressureReading".utf8)'),
    # `id = entry.id` and the start occur first for an entry, then for its tombstone.
    Mutant("idnotsealed", R, "id = entry.id", "id = UUID()", mode="stmt", nth=0),
    Mutant("startnotsealed", R, "start = entry.start.timeIntervalSinceReferenceDate", "start = 0", mode="stmt", nth=0),
    Mutant("endnotsealed", R, "end = entry.end?.timeIntervalSinceReferenceDate", "end = nil", mode="stmt"),
    Mutant("severitynotsealed", R, "severity = entry.severity?.code ?? 0", "severity = 0", mode="stmt"),
    Mutant("layoutwrong", R, "Data([Self.layout])", "Data([2])"),
    Mutant("endflagnotsealed", R, "end == nil ? 0 : 1", "0"),
    Mutant("endvaluenotsealed", R, "(end ?? 0).bigEndianBytes", "Double(0).bigEndianBytes"),
    Mutant("littleendian", R, "withUnsafeBytes(of: bigEndian) { Data($0) }", "withUnsafeBytes(of: littleEndian) { Data($0) }"),
    Mutant("endnotopened", R, "bytes[25] == 1", "false"),
    Mutant("startopenedasend", R, "start = Double(bigEndian: bytes[17 ..< 25])", "start = Double(bigEndian: bytes[26 ..< 34])", mode="stmt"),
    # The mutant before this one writes the end's bytes into its new text, ahead of the end's own.
    Mutant("endopenedasstart", R, "Double(bigEndian: bytes[26 ..< 34])", "Double(bigEndian: bytes[17 ..< 25])", nth=1),
    Mutant("severitynotopened", R, "severity = bytes[34]", "severity = 0", mode="stmt"),
    Mutant("startopenedwrong", R, "Date(timeIntervalSinceReferenceDate: plaintext.start)",
           "Date(timeIntervalSince1970: plaintext.start)"),
    Mutant("mildopenedasmoderate", R, "self = .mild", "self = .moderate", mode="stmt"),
    Mutant("severecodelost", R, "self = .severe", "return nil", mode="stmt"),

    # Reading and writing through the model actor.
    Mutant("insertdropped", A, "modelContext.insert(try SealedMigraineEntry(entry, modified: Date(), sealedWith: dataKey))",
           "_ = try SealedMigraineEntry(entry, modified: Date(), sealedWith: dataKey)", mode="stmt"),
    # Keeping an entry once. The mutants of the comparison keep it in their else branch, so each
    # finds it once.
    Mutant("appendheldagain", A, "guard !holds(entry) else { return }", "", mode="stmt"),
    Mutant("appendlookswronghour", AP, "SealedMigraineEntry.hour(of: entry.start)", "SealedMigraineEntry.hour(of: entry.start) - 1"),
    Mutant("appendanyheldskips", AP, HELD, "true"),
    Mutant("appendremovedagain", AP, HELD, "(try? record.entry(openedWith: key(of: record)))?.id == entry.id"),
    Mutant("appendunopenedrefuses", AP, HELD, "((try? record.opened(with: key(of: record)))?.id ?? entry.id) == entry.id"),
    Mutant("appendotherkeyunread", AP, HELD, "(try? record.opened(with: dataKey).id) == entry.id"),
    Mutant("savedropped", A, "try modelContext.save()", "", mode="stmt"),
    # The removal's own rollback comes first in the file; this is the save's.
    Mutant("rollbackdropped", A, "modelContext.rollback()", "", mode="stmt", nth=1),
    Mutant("saveerrorasfetch", A, "throw .cannotSave", "throw .cannotFetch", mode="stmt"),
    # The fetch comes before the save in the file, so the `throw .cannotFetch` the mutant before this
    # one writes is after the fetch's own.
    Mutant("fetcherrorassave", A, "throw .cannotFetch", "throw .cannotSave", mode="stmt", nth=0),
    Mutant("firsthourlate", A, "SealedMigraineEntry.hour(of: start)", "SealedMigraineEntry.hour(of: start) + 1"),
    Mutant("lasthourearly", A, "SealedMigraineEntry.hour(of: end)", "SealedMigraineEntry.hour(of: end) - 1"),
    # The first of each pair keeps its `old` in the else branch, so the second finds it once.
    Mutant("startexclusive", A, "$0.start >= start", "$0.start > start"),
    Mutant("startignored", A, "$0.start >= start", "true"),
    Mutant("endexclusive", A, "$0.start <= end", "$0.start < end"),
    Mutant("endignored", A, "$0.start <= end", "true"),
    Mutant("unsorted", A, "$0.start < $1.start", "false"),
    # Removing an entry.
    Mutant("removewronghour", A, "SealedMigraineEntry.hour(of: entry.start)", "SealedMigraineEntry.hour(of: entry.start) - 1"),
    Mutant("removeidunchecked", A, "opened.id == entry.id", "true"),
    Mutant("notfoundunthrown", A, "guard !matching.isEmpty else { throw .entryNotFound }", "", mode="stmt"),
    Mutant("notfoundasfetch", A, "throw .entryNotFound", "throw .cannotFetch", mode="stmt"),
    Mutant("tombstonedropped", A, "try record.resealAsDeleted(opened, modified: removed, with: key(of: record))", "", mode="stmt"),
    # Each match left as a tombstone as it is opened, so a record in the hour that won't open leaves
    # the ones before it pending for the next save.
    Mutant("tombstonedasopened", A, "matching.append((record, opened))",
           "matching.append((record, opened))\ntry record.resealAsDeleted(opened, modified: Date(), with: key(of: record))", mode="stmt"),
    # `try save()` occurs first in the append.
    Mutant("removalunsaved", A, "try save()", "", mode="stmt", nth=1),

    # Removing every entry.
    # Ahead of removeallskipped, whose `old` this one's holds.
    Mutant("removeallmakeskey", S, NO_KEY_GUARD + "\n            try await modelActor.removeAll()",
           "try await handle.modelActor(for: .background).removeAll()", mode="stmt"),
    Mutant("removeallskipped", S, "try await modelActor.removeAll()", "_ = modelActor", mode="stmt"),
    Mutant("removealldeletesnothing", V, "try modelContext.delete(model: SealedMigraineEntry.self)", "", mode="stmt"),
    Mutant("removallerrorasfetch", V, "throw .cannotSave", "throw .cannotFetch", mode="stmt"),

    # The clock entries are dated by.
    Mutant("clockstopped", W, "Date()", "Date(timeIntervalSince1970: 0)"),

    # The kind, sealed: its codes, the joint location's, the name's length and slot.
    Mutant("kindnotsealed", R, "kind = entry.kind", "kind = .migraine", mode="stmt"),
    Mutant("kindbytesdropped", R, "kind.bytes", "PainKind.migraine.bytes"),
    Mutant("headacheopenedasmigraine", PK, "self = .headache", "self = .migraine", mode="stmt"),
    Mutant("backpainopenedasjoint", PK, "self = .backPain", "self = .jointPain(nil)", mode="stmt"),
    Mutant("locationnotsealed", PK, "location?.code ?? 0", "0"),
    Mutant("namelengthnotsealed", PK, "UInt8(name.count)", "0"),
    Mutant("namenotpadded", PK, "Data(count: PainName.maximumByteCount - name.count)", "Data()"),
    # Layout 3's and 2's kind, then layout 4's, which comes first in the file.
    Mutant("kindopenedfromlocation", R, "bytes[35]", "bytes[36]", nth=1),
    Mutant("layoutfourkindopenedfromlocation", R, "bytes[35]", "bytes[36]", nth=0),
    # nth=2: `kindnotsealed` writes one ahead of it, and the tombstone's comes before layout 1's.
    Mutant("layoutonereadasheadache", R, "kind = .migraine", "kind = .headache", mode="stmt", nth=2),
    Mutant("endflagunchecked", R, "guard bytes[25] <= 1 else { throw .damagedEntry }", "", mode="stmt"),
    Mutant("namelengthunchecked", PK, "length <= PainName.maximumByteCount", "true"),
    Mutant("paddingunchecked", PK, "slot.dropFirst(1 + length).allSatisfy({ $0 == 0 })", "true"),
    Mutant("locationonotherkind", PK, "code == 3 || location == 0", "true"),
    Mutant("nameonotherkind", PK, "code == 5 || length == 0", "true"),
    Mutant("untrimmednameopened", PK, "name.description == text", "true"),
    Mutant("unknownkindasmigraine", PK, "throw .damagedEntry", "self = .migraine", mode="stmt", nth=3),
    Mutant("unknownlocationasnone", PK, "throw .damagedEntry", "return nil", mode="stmt", nth=4),
    Mutant("kneesopenedashands", PK, "self = .knees", "self = .hands", mode="stmt"),
    # nth=1: the joint location accessor's `return nil` comes first.
    Mutant("locationzeroasother", PK, "return nil", "self = .other", mode="stmt", nth=1),

    # The kind itself.
    Mutant("entrykindignored", E, "self.kind = kind", "self.kind = .migraine", mode="stmt", nth=0),
    Mutant("headachenotheadache", P, "self == .headache", "false"),
    Mutant("everykindheadache", P, "self == .migraine", "true"),
    Mutant("nameuntrimmed", N, "text.trimmingCharacters(in: .whitespacesAndNewlines)", "text"),
    Mutant("emptyallowed", N, "guard !trimmed.isEmpty else { throw .empty }", "", mode="stmt"),
    Mutant("longallowed", N, "guard trimmed.utf8.count <= Self.maximumByteCount else { throw .tooLong }", "", mode="stmt"),
    Mutant("limitoffbyone", N, "trimmed.utf8.count <= Self.maximumByteCount", "trimmed.utf8.count < Self.maximumByteCount"),
    Mutant("limitincharacters", N, "trimmed.utf8.count", "trimmed.count", nth=1),
    Mutant("emptyastoolong", N, "throw .empty", "throw .tooLong", mode="stmt"),

    # The kind as JSON. The key's raw value "where" isn't planted: a raw value must be a literal.
    Mutant("locationnotdecoded", C, "self = .jointPain(try container.decodeIfPresent(JointLocation.self, forKey: .location))", "self = .jointPain(nil)", mode="stmt"),
    Mutant("locationnotencoded", C, "try container.encodeIfPresent(location, forKey: .location)", "", mode="stmt"),
    Mutant("othernamenotencoded", C, "try container.encode(name.description, forKey: .name)", "", mode="stmt"),
    Mutant("unknownkinddecodedasmigraine", C,
           'throw DecodingError.dataCorruptedError(forKey: .kind, in: container, debugDescription: "No kind of pain this version knows")',
           "self = .migraine", mode="stmt"),
    Mutant("badnamedecodedasmigraine", C,
           'throw DecodingError.dataCorruptedError(forKey: .name, in: container, debugDescription: "Not a name a kind of pain takes")',
           "self = .migraine", mode="stmt"),
    Mutant("backpainencodedasheadache", C, '"backPain"', '"headache"', nth=1),

    # The words.
    Mutant("jointnameunlocated", D, 'location?.phrase.map { "joint pain \\($0)" } ?? "joint pain"', '"joint pain"'),
    Mutant("titlelowercase", D, "name.prefix(1).uppercased() + name.dropFirst()", "name"),
    Mutant("firstpersonheadachearticle", D, '"I have a headache"', '"I have headache"'),
    Mutant("firstpersonjointunlocated", D, 'location?.firstPersonPhrase.map { "I have joint pain \\($0)" } ?? "I have joint pain"', '"I have joint pain"'),
    Mutant("countedmigrainesingular", D, 'count == 1 ? "1 migraine" : "\\(count) migraines"', '"\\(count) migraines"'),
    Mutant("countedepisodesingular", D, 'count == 1 ? "1 episode of \\(name)" : "\\(count) episodes of \\(name)"', '"\\(count) episodes of \\(name)"'),
    Mutant("kneesphraseashands", D, '"in the knees"', '"in the hands"', nth=1),
    Mutant("otherlocationphrased", D, "nil", '"somewhere else"', nth=1),
    Mutant("otherlocationtitle", D, '"Somewhere else"', '"Other"', nth=1),

    # The main kind preference.
    Mutant("mainkindnotcached", M, ".cached", "Scope.unique as Scope"),
    Mutant("mainkindnotkept", M, "defaults.set(try? encoder.encode(kind), forKey: Self.key)", "", mode="stmt"),
    Mutant("mainkindnottold", M, "picks.send(kind)", "", mode="stmt"),
    Mutant("mainkinddefaultheadache", M, ".migraine", ".headache"),
    Mutant("mainkindsubscribedlate", M, "subscription.next()", "picks.makeSubscription().next()"),
    Mutant("mainkindalwayspicked", M, "picked != nil", "true"),
    Mutant("mainkindneverpicked", M, "picked != nil", "false"),
    # The category each risk model is for.
    Mutant("jointkeepslocation", G, "self.kind = .jointPain(nil)", "self.kind = kind", mode="stmt"),
    Mutant("headacheasmigraine", G, "key = .headache", "key = .migraine", mode="stmt"),
    Mutant("backpainasjoint", G, "key = .backPain", "key = .jointPain", mode="stmt"),
    Mutant("othernamenotfolded", G, "key = .other(name.folded)", "key = .other(name.description)", mode="stmt"),
    Mutant("equalbykind", G, "lhs.key == rhs.key", "lhs.kind == rhs.kind"),
    Mutant("hashedbykind", G, "hasher.combine(key)", "hasher.combine(kind)", mode="stmt"),
    Mutant("sortedbackwards", G, "lhs.key < rhs.key", "lhs.key > rhs.key"),
    Mutant("casekept", G, "description.folding(options: .caseInsensitive, locale: nil)", "description"),
    Mutant("whitespacekept", G, "folded.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) }", "folded.unicodeScalars"),
    Mutant("newlineskept", G, "CharacterSet.whitespacesAndNewlines", "CharacterSet.whitespaces"),
    # The categories a log holds, which the history's filter offers.
    # Each the whole expression, as a later mutant's text must still occur once inside the earlier
    # ones' switches.
    Mutant("presentunsorted", G, "entries.map(\\.kind.category).filter { seen.insert($0).inserted }.sorted()", "entries.map(\\.kind.category).filter { seen.insert($0).inserted }"),
    Mutant("presentrepeats", G, "entries.map(\\.kind.category).filter { seen.insert($0).inserted }.sorted()", "entries.map(\\.kind.category).sorted()"),
    Mutant("presentnamedbylast", G, "entries.map(\\.kind.category).filter { seen.insert($0).inserted }.sorted()", "entries.reversed().map(\\.kind.category).filter { seen.insert($0).inserted }.sorted()"),
    Mutant("decodedasmigraine", G, "self = try PainKind(from: decoder).category", "self = PainKind.migraine.category", mode="stmt"),
    # The words a risk names a kind with.
    Mutant("onemoreplural", D, "\"1 more migraine\"", "\"1 more migraines\""),
    Mutant("moreheadacheasmigraine", D, "\"\\(count) more headaches\"", "\"\\(count) more migraines\""),
    Mutant("moreepisodessingular", D, "\"1 more episode of \\(name)\"", "\"1 more episodes of \\(name)\""),
    Mutant("pluralheadache", D, "\"headaches\"", "\"migraines\"", nth=1),
    Mutant("pluralepisodes", D, "\"episodes of \\(name)\"", "name"),
    # The filter a screen shows the log by.
    Mutant("choicesfromone", Q, "guard categories.count > 1 else { return [] }", "guard !categories.isEmpty else { return [] }", mode="stmt"),
    Mutant("choicesfromthree", Q, "guard categories.count > 1 else { return [] }", "guard categories.count > 2 else { return [] }", mode="stmt"),
    Mutant("choicesnoall", Q, "return [.all] + categories.map(PainKindFilter.only)", "return categories.map(PainKindFilter.only)", mode="stmt"),
    Mutant("allexcludes", Q, "true", "false"),
    Mutant("onlyincludesall", Q, "entry.kind.category == category", "true"),
    Mutant("onlyexcludesit", Q, "entry.kind.category == category", "entry.kind.category != category"),
    Mutant("resolvedkeepsany", Q, "Self.choices(among: categories).contains(self) ? self : .all", "self"),
    Mutant("resolvedalwaysall", Q, "Self.choices(among: categories).contains(self) ? self : .all", ".all"),
    Mutant("resolvedheldcategory", Q, "Self.choices(among: categories).contains(self) ? self : .all", "(self == .all || categories.contains { .only($0) == self }) ? self : .all"),
    # What came before an entry: the triggers, their name, their words, how they are sealed in
    # layout 3 and read from layouts 2 and 3, and the update that changes them in place.
    Mutant("triggersemptyignoresother", Y, "common.isEmpty && other == nil", "common.isEmpty"),
    Mutant("triggersemptyignorescommon", Y, "common.isEmpty && other == nil", "other == nil"),
    Mutant("togglingonlyremoves", Y, "            toggled.common.insert(trigger)", None, mode="stmt"),
    Mutant("togglingonlyinserts", Y, "toggled.common.remove(trigger) == nil", "true"),
    Mutant("triggernamenottrimmed", Z, "text.trimmingCharacters(in: .whitespacesAndNewlines)", "text"),
    Mutant("triggernameemptyallowed", Z, "!trimmed.isEmpty", "true"),
    Mutant("triggernamelimitexclusive", Z, "trimmed.utf8.count <= Self.maximumByteCount", "trimmed.utf8.count < Self.maximumByteCount"),
    Mutant("triggernamelimitcharacters", Z, "trimmed.utf8.count", "trimmed.count", nth=1),
    Mutant("triggernamelimitwider", Z, "64", "65", nth=0),
    Mutant("triggernamepoorsleep", X, "\"poor sleep\"", "\"sleep\"", nth=1),
    Mutant("triggernamestress", X, "\"stress\"", "\"stressed\"", nth=0),
    Mutant("triggernamealcohol", X, "\"alcohol\"", "\"drink\""),
    Mutant("triggernamecaffeine", X, "\"caffeine\"", "\"coffee\""),
    Mutant("triggernameskippedmeal", X, "\"skipped meal\"", "\"hunger\""),
    Mutant("triggernameperiod", X, "\"period\"", "\"menstruation\""),
    Mutant("triggernamebrightlight", X, "\"bright light or screens\"", "\"bright light\"", nth=1),
    Mutant("triggernamestrongsmell", X, "\"strong smell\"", "\"smell\""),
    Mutant("triggertitlelowercase", X, "name.prefix(1).uppercased() + name.dropFirst()", "name"),
    Mutant("triggernamesalphabetical", X, "Trigger.allCases.filter(common.contains).map(\\.name)", "common.map(\\.name).sorted()"),
    Mutant("triggernamesnoother", X, "[other?.description].compactMap { $0 }", "[String]()"),
    Mutant("triggermasknotsealed", B, "common.reduce(UInt8(0)) { $0 | $1.bit }", "UInt8(0)"),
    Mutant("triggernamenotsealed", B, "Data(other?.description.utf8 ?? \"\".utf8)", "Data()"),
    Mutant("triggerlengthnotsealed", B, "UInt8(name.count)", "UInt8(0)"),
    Mutant("triggerpaddingshort", B, "TriggerName.maximumByteCount - name.count", "TriggerName.maximumByteCount - name.count - 1"),
    Mutant("triggermasknotopened", B, "code & $0.bit != 0", "false"),
    Mutant("triggermaskinverted", B, "code & $0.bit != 0", "code & $0.bit == 0"),
    Mutant("triggerlengthunchecked", B, "length <= TriggerName.maximumByteCount", "true"),
    Mutant("triggerpaddingunchecked", B, "slot.dropFirst(1 + length).allSatisfy({ $0 == 0 })", "true"),
    Mutant("triggeronebytenamedropped", B, "length > 0", "length > 1"),
    Mutant("triggeruntrimmedaccepted", B, "name.description == text", "true"),
    Mutant("triggerbitstressclash", B, "1 << 1", "1 << 0"),
    Mutant("triggerbitsmellclash", B, "1 << 7", "1 << 6"),
    # A case pattern isn't an expression, so layout 2 is planted on its identifier: read as no layout written.
    Mutant("layouttwonotread", R, "UInt8(2)", "UInt8(5)"),
    Mutant("triggersnotopened", R, "bytes.count == Self.byteCountWithoutVersion ? Triggers(code: bytes[102], name: bytes[103 ..< 168]) : Triggers()", "Triggers()"),
    Mutant("layoutfourtriggersnotopened", R, "deleted ? Triggers() : try Triggers(code: bytes[102], name: bytes[103 ..< 168])", "Triggers()"),
    Mutant("triggersnotsealed", R, "triggers.sealedBytes", "Data(count: 66)"),
    Mutant("triggersfromentrylost", R, "entry.triggers", "Triggers()"),
    Mutant("triggersfromplaintextlost", R, "plaintext.triggers", "Triggers()"),
    Mutant("replacingtriggerskeepsold", E, "MigraineEntry(id: id, start: start, end: end, severity: severity, kind: kind, triggers: triggers)", "self"),
    Mutant("replacingtriggersdropskind", E, "MigraineEntry(id: id, start: start, end: end, severity: severity, kind: kind, triggers: triggers)", "MigraineEntry(id: id, start: start, end: end, severity: severity, triggers: triggers)"),
    Mutant("updatetriggerseager", S, "return " + TRIGGERS_WORK, "let work = " + TRIGGERS_WORK + "\nwork.run()\nreturn work", mode="stmt"),
    Mutant("updatetriggersskipped", S, "try await modelActor.updateTriggers(of: entry, to: triggers)", "_ = modelActor", mode="stmt", nth=1),
    Mutant("updatetriggersotherhour", U, "SealedMigraineEntry.hour(of: entry.start)", "SealedMigraineEntry.hour(of: entry.start) + 1"),
    Mutant("updatetriggersanyid", U, "opened.id == entry.id", "true"),
    Mutant("updatetriggersnotfoundquiet", U, "        guard !kept.isEmpty else { throw .entryNotFound }", None, mode="stmt"),
    Mutant("updatetriggersnotresealed", U, "                try record.reseal(opened.replacingTriggers(with: triggers), modified: changed, with: key(of: record))", None, mode="stmt"),
    Mutant("updatetriggersdatedepoch", U, "Date()", "Date(timeIntervalSinceReferenceDate: 0)"),
    Mutant("updatetriggersfrompassedcopy", U, "opened.replacingTriggers(with: triggers)", "entry.replacingTriggers(with: triggers)"),
    Mutant("updatetriggersnotsaved", U, "            try save()", None, mode="stmt"),
    Mutant("updatetriggersnorollback", U, "            modelContext.rollback()", None, mode="stmt"),
    # Each entry opened, and sealed again, with the key it names.
    Mutant("otherkeyunchecked", H, "_ = try dataKeys.dataKey(identifiedBy: first.keyIdentifier)", "", mode="stmt"),
    Mutant("currentkeyasked", A, "if identifier == dataKey.identifier { return dataKey }", "", mode="stmt"),
    Mutant("otherkeyascurrent", A, "dataKeys.dataKey(identifiedBy: identifier)", "dataKey"),
    # `key(of: record)` occurs where the entry is opened, then where it is sealed again.
    Mutant("resealedundercurrent", U, "key(of: record)", "dataKey", nth=1),

    # The version each record holds: when it was changed, and whether it is a tombstone.
    Mutant("modifiednotsealed", R, "self.modified = modified.timeIntervalSinceReferenceDate", "self.modified = 0", mode="stmt", nth=0),
    Mutant("tombstonenotdeleted", R, "deleted = true", "deleted = false", mode="stmt"),
    Mutant("deletedflagnotread", R, "deleted = bytes[176] == 1", "deleted = false", mode="stmt"),
    Mutant("modifiednotread", R, "modified = Double(bigEndian: bytes[168 ..< 176])", "", mode="stmt"),
    Mutant("deletedflagunchecked", R, "guard bytes[176] <= 1 else { throw .damagedEntry }", "", mode="stmt"),
    Mutant("versionbyteslost", R, "(modified ?? 0).bigEndianBytes + Data([deleted ? 1 : 0])", "Data(count: 9)"),
    Mutant("deletedbytelost", R, "Data([deleted ? 1 : 0])", "Data([0])"),
    Mutant("receivedunsynced", R, "        synced = true", "", mode="stmt"),

    # The sync's calls on the store.
    Mutant("unsyncedskipped", S, "try await handle.modelActorWithoutMakingAKey()?.unsyncedRecords(limit: limit) ?? []", "[]"),
    # Each ahead of the skipped one whose `old` it holds, as removeallmakeskey is.
    Mutant("marksyncedmakeskey", S, NO_KEY_GUARD + "\n            try await modelActor.markSynced(records)",
           "try await handle.modelActor(for: .background).markSynced(records)", mode="stmt"),
    Mutant("markallunsyncedmakeskey", S, NO_KEY_GUARD + "\n            try await modelActor.markAllUnsynced()",
           "try await handle.modelActor(for: .background).markAllUnsynced()", mode="stmt"),
    Mutant("marksyncedskipped", S, "try await modelActor.markSynced(records)", "_ = modelActor", mode="stmt"),
    Mutant("receiveskipped", S, "try await handle.modelActor(for: .background).receive(records)", "_ = try await handle.modelActor(for: .background)", mode="stmt"),
    Mutant("markallunsyncedskipped", S, "try await modelActor.markAllUnsynced()", "_ = modelActor", mode="stmt"),

    # Each call but keeping on a log that holds nothing, with no key held: it makes none, and answers
    # as an empty log. Each mutant opens the store as a write does.
    Mutant("entriesmakekey", S, "try await handle.modelActorWithoutMakingAKey()?.entries(in: interval) ?? []",
           "try await handle.modelActor(for: .background).entries(in: interval)"),
    # unsyncedskipped keeps this one's `old` in its else branch.
    Mutant("unsyncedmakekey", S, "try await handle.modelActorWithoutMakingAKey()?.unsyncedRecords(limit: limit) ?? []",
           "try await handle.modelActor(for: .background).unsyncedRecords(limit: limit)"),
    # `throw MigraineLogError.entryNotFound` occurs in the removal, then the trigger update, each
    # twice once the eager mutants copy them.
    Mutant("emptyremovequiet", S, "throw MigraineLogError.entryNotFound", "return", mode="stmt", nth=1),
    Mutant("emptytriggersquiet", S, "throw MigraineLogError.entryNotFound", "return", mode="stmt", nth=3),
    Mutant("zerolimitunbounded", J, "guard limit > 0 else { return [] }", "", mode="stmt"),
    Mutant("limitignored", J, "descriptor.fetchLimit = limit", "", mode="stmt"),
    Mutant("unnamedsentunnamed", J, "record.syncName = UUID().uuidString", "", mode="stmt"),
    Mutant("markedwhatchanged", J, "sent[$0.syncName] == $0.sealed", "true"),
    # `record.synced = true` occurs in markSynced, then where the remote version wins, then where both
    # are the same; `try save()` in each call in turn; `record.synced = false` where the local version
    # wins, then in markAllUnsynced.
    Mutant("marksyncednothing", J, "record.synced = true", "", mode="stmt", nth=0),
    Mutant("remotewinunsynced", J, "record.synced = true", "", mode="stmt", nth=1),
    Mutant("sameunsynced", J, "record.synced = true", "", mode="stmt", nth=2),
    Mutant("namesunsaved", J, "try save()", "", mode="stmt", nth=0),
    Mutant("marksyncedunsaved", J, "try save()", "", mode="stmt", nth=1),
    Mutant("receiveunsaved", J, "try save()", "", mode="stmt", nth=2),
    Mutant("markallunsaved", J, "try save()", "", mode="stmt", nth=3),
    Mutant("localwinsynced", J, "record.synced = false", "record.synced = true", mode="stmt", nth=0),
    Mutant("markallnothing", J, "record.synced = false", "", mode="stmt", nth=1),
    Mutant("remotewinsignored", J, "merge.remoteWins", "false"),
    Mutant("sameignored", J, "merge.same", "false"),
    Mutant("remotesealedignored", J, "record.sealed = remote.sealed", "", mode="stmt"),
    Mutant("remotekeyignored", J, "record.keyIdentifier = remote.keyIdentifier", "", mode="stmt"),
    Mutant("newrecordnotkept", J, "modelContext.insert(SealedMigraineEntry(remote.record))", "", mode="stmt"),
    Mutant("lastinbatchwins", J, "!LastWriterWins.prefers(version, over: earlier.version)", "false"),
    Mutant("damagedrecordthrows", J, "                continue", "                throw .damagedEntry", mode="stmt"),

    # The last writer wins.
    Mutant("tombstoneunpreferred", L, "remote.isDeleted != local.isDeleted", "false"),
    Mutant("tombstoneloses", L, "return remote.isDeleted", "return local.isDeleted", mode="stmt"),
    Mutant("untimedlast", L, "remote.modified ?? -.infinity", "remote.modified ?? .infinity"),
    Mutant("earlierwins", L, "return localTime.isTotallyOrdered(belowOrEqualTo: remoteTime)", "return remoteTime.isTotallyOrdered(belowOrEqualTo: localTime)", mode="stmt"),
    Mutant("timeignored", L, "remoteTime.isTotallyOrdered(belowOrEqualTo: localTime) != localTime.isTotallyOrdered(belowOrEqualTo: remoteTime)", "false"),
    Mutant("tiebreakreversed", L, "local.plaintext.lexicographicallyPrecedes(remote.plaintext)", "remote.plaintext.lexicographicallyPrecedes(local.plaintext)"),
    Mutant("sameversionreplaces", L, "local.plaintext.lexicographicallyPrecedes(remote.plaintext)", "true"),

    # Starting over: the records under missing keys, found and removed.
    Mutant("missingkeysforgotten", MK, "keyIdentifiers = missing", "keyIdentifiers = []", mode="stmt"),
    Mutant("everykeymissing", MK, "!Self.holds(identifier, in: dataKeys)", "true"),
    Mutant("heldkeymissing", MK, "            return false", "            return true", mode="stmt"),
    Mutant("entriesnotremoved", MK, "try context.delete(model: SealedMigraineEntry.self, where: #Predicate { $0.keyIdentifier == identifier })", "", mode="stmt"),
    Mutant("sharedkeystillfailed", H, "            state = .unopened", "", mode="stmt"),
    Mutant("forgetswhilemissing", H, "!missing.exist", "true"),
    Mutant("forgetseveryfailure", H, "error.isAboutAMissingKey", "true"),
    Mutant("wrongkeyremembered", H, "self == .missingDataKey || self == .wrongDataKey", "self == .missingDataKey"),
    Mutant("startoverwaitsongate", H, ".personLogged", ".background", nth=1),
    Mutant("startoveropensnothing", H, "        state = .opened(try store.modelActor(sealedUnder: dataKey, dataKeys: dataKeys))", "        _ = try store.modelActor(sealedUnder: dataKey, dataKeys: dataKeys)", mode="stmt"),
    Mutant("openedholdsnone", H, "return try await modelActor.holdsRecordsUnderMissingKeys(dataKeys: dataKeys)", "return false", mode="stmt"),
    Mutant("openedremovesnothing", H, "try await modelActor.removeRecordsUnderMissingKeys(dataKeys: dataKeys)", "", mode="stmt"),
    Mutant("holdsnone", S, "DeferredTask { try await handle.holdsRecordsUnderMissingKeys() }", "DeferredTask { false }"),
    Mutant("removesnothing", S, "            try await handle.removeRecordsUnderMissingKeys()", "", mode="stmt"),

    # The revision. Each `changes.advance()` in its call's defer, counted in the order the file holds
    # them once appendeager, removeeager and updatetriggerseager have copied theirs ahead of each
    # original: the append's copy and original (0, 1), the removal's (2, 3), the trigger update's (4,
    # 5), the start update's original (6), then removeAll (7), receive (8) and
    # removeRecordsUnderMissingKeys (9). Each mutant leaves its original in place, so the later
    # indices stay as they are. The start update's mutants come last, so its eager copy is made after
    # every index above is counted.
    Mutant("revisionconstant", S, "changes.current", "0"),
    Mutant("revisionnevercounts", "StoreRevision.swift", "        count.wrappingAdd(1, ordering: .releasing)", "", mode="stmt"),
    Mutant("revisionreadsnothing", "StoreRevision.swift", "count.load(ordering: .acquiring)", "0"),
    Mutant("appendrevisionkept", S, "changes.advance()", "", mode="stmt", nth=1),
    Mutant("removerevisionkept", S, "changes.advance()", "", mode="stmt", nth=3),
    Mutant("triggersrevisionkept", S, "changes.advance()", "", mode="stmt", nth=5),
    Mutant("removeallrevisionkept", S, "changes.advance()", "", mode="stmt", nth=7),
    Mutant("receiverevisionkept", S, "changes.advance()", "", mode="stmt", nth=8),
    Mutant("startoverrevisionkept", S, "changes.advance()", "", mode="stmt", nth=9),
    Mutant("markedsyncedcounts", S, "try await modelActor.markSynced(records)", "try await modelActor.markSynced(records)\nchanges.advance()", mode="stmt"),

    # Changing an entry's start (MT-125), last so its eager copy shifts no index above. Not planted:
    # the rollback, equivalent as the trigger update's is (updatetriggersnorollback), and the entry
    # passed in place of the one opened, which holds the same fields in every caller.
    Mutant("replacingstartkeepsold", E, "MigraineEntry(id: id, start: newStart, end: end, severity: severity, kind: kind, triggers: triggers)", "self"),
    Mutant("resealedinoldhour", R, "Self.hour(of: entry.start)", "hour", nth=1),
    Mutant("resealedhournotfiled", R, "        hour = newHour", None, mode="stmt"),
    Mutant("updatestarteager", S, "return " + START_WORK, "let work = " + START_WORK + "\nwork.run()\nreturn work", mode="stmt"),
    Mutant("updatestartskipped", S, "try await modelActor.updateStart(of: entry, to: start)", "_ = modelActor", mode="stmt", nth=1),
    # The guard's throw: the removal's copy and original (0, 1), the trigger update's (2, 3), then the
    # start update's copy and original (4, 5).
    Mutant("emptystartquiet", S, "throw MigraineLogError.entryNotFound", "return", mode="stmt", nth=5),
    # The start update's copy (6) and original (7) among the `changes.advance()` counted above.
    Mutant("startrevisionkept", S, "changes.advance()", "", mode="stmt", nth=7),
    Mutant("updatestartotherhour", ST, "SealedMigraineEntry.hour(of: entry.start)", "SealedMigraineEntry.hour(of: entry.start) + 1"),
    Mutant("updatestartanyid", ST, "opened.id == entry.id", "true"),
    Mutant("updatestartnotfoundquiet", ST, "        guard !kept.isEmpty else { throw .entryNotFound }", None, mode="stmt"),
    Mutant("updatestartnotresealed", ST, "                try record.reseal(opened.replacingStart(with: start), modified: changed, with: key(of: record))", None, mode="stmt"),
    Mutant("updatestartdatedepoch", ST, "Date()", "Date(timeIntervalSinceReferenceDate: 0)"),
    Mutant("updatestartnotsaved", ST, "            try save()", None, mode="stmt"),
    Mutant("updatestartresealedundercurrent", ST, "key(of: record)", "dataKey", nth=1),

    # Changing an entry's kind (MT-141), last in the store's file and here, so no index above moves.
    # Not planted: the rollback, equivalent as the trigger update's is.
    Mutant("replacingkindkeepsold", E, "MigraineEntry(id: id, start: start, end: end, severity: severity, kind: newKind, triggers: triggers)", "self"),
    Mutant("updatekindeager", S, "return " + KIND_WORK, "let work = " + KIND_WORK + "\nwork.run()\nreturn work", mode="stmt"),
    # The eager copy before this one writes the call into its new text, so this one's is the second.
    Mutant("updatekindskipped", S, "try await modelActor.updateKind(of: entry, to: kind)", "_ = modelActor", mode="stmt", nth=1),
    # The guard's throw: by now the removal's, the trigger update's and the start update's, each with
    # its eager copy (0 to 5), then the kind update's copy and original (6, 7).
    Mutant("emptykindquiet", S, "throw MigraineLogError.entryNotFound", "return", mode="stmt", nth=7),
    # The kind update's original is the last `changes.advance()` (13), after its eager copy (12).
    Mutant("kindrevisionkept", S, "changes.advance()", "", mode="stmt", nth=13),
    Mutant("updatekindotherhour", KD, "SealedMigraineEntry.hour(of: entry.start)", "SealedMigraineEntry.hour(of: entry.start) + 1"),
    Mutant("updatekindanyid", KD, "opened.id == entry.id", "true"),
    Mutant("updatekindnotfoundquiet", KD, "        guard !kept.isEmpty else { throw .entryNotFound }", None, mode="stmt"),
    Mutant("updatekindnotresealed", KD, "                try record.reseal(opened.replacingKind(with: kind), modified: changed, with: key(of: record))", None, mode="stmt"),
    Mutant("updatekinddatedepoch", KD, "Date()", "Date(timeIntervalSinceReferenceDate: 0)"),
    Mutant("updatekindnotsaved", KD, "            try save()", None, mode="stmt"),
    Mutant("updatekindresealedundercurrent", KD, "key(of: record)", "dataKey", nth=1),

    # Whether a tap probably repeats an entry (MT-150), and the words that ask about it.
    Mutant("repeatanykind", E, "kind == self.kind", "true"),
    Mutant("repeatanytime", E, "abs(now.timeIntervalSince(start)) <= Self.repeatWindow", "true"),
    Mutant("repeatwindowopen", E, "abs(now.timeIntervalSince(start)) <= Self.repeatWindow", "abs(now.timeIntervalSince(start)) < Self.repeatWindow"),
    # The open window's copy comes first, so the original is the second.
    Mutant("repeataheadonly", E, "abs(now.timeIntervalSince(start))", "now.timeIntervalSince(start)", nth=1),
    Mutant("repeatwindowhour", E, "2 * 60 * 60", "60 * 60"),
    Mutant("nounphrasebare", D, '"a \\(name)"', "name"),
    # When an entry was last changed, read back and no part of what makes two entries equal (MT-160).
    Mutant("changedatdropped", R, "plaintext.modified.map(Date.init(timeIntervalSinceReferenceDate:))", "Date?.none"),
    Mutant("equalwhateverthetriggers", E, "first.triggers == second.triggers", "true"),
    Mutant("equalwhatevertheend", E, "first.end == second.end", "true"),
    Mutant("equalwhatevertheseverity", E, "first.severity == second.severity", "true"),
    Mutant("equalwhateverthekind", E, "first.kind == second.kind", "true"),
    Mutant("equalwhateverthestart", E, "first.start == second.start", "true"),
    # The look through the log for a probable repeat.
    Mutant("repeatneverfound", RL, "$0.isProbablyRepeated(by: entry.kind, at: entry.start)", "false"),
    Mutant("anyentryrepeats", RL, "$0.isProbablyRepeated(by: entry.kind, at: entry.start)", "true"),
    Mutant("lookuplimitignored", RL, "log.entries(in: window).eraseToAnyUnitOfWork().toAsyncSequence().timeout(limit, clock: clock)",
           "log.entries(in: window).eraseToAnyUnitOfWork().toAsyncSequence().timeout(.seconds(1), clock: clock)"),
    Mutant("oldestrepeatgiven", RL, "$0.start < $1.start", "$0.start > $1.start"),
    Mutant("repeatbeforemissed", RL, "-MigraineEntry.repeatWindow", "0"),
    Mutant("repeataftermissed", RL, "entry.start.addingTimeInterval(MigraineEntry.repeatWindow)", "entry.start"),
]
