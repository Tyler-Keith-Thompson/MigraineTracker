# Planted bugs for MigraineLog; run with `just mutate MigraineLog`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/MigraineLog/<file>
# (or `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression.
# Every mutant must be caught; one that survives needs a test, or a note here saying why it is
# equivalent to the original.
#
# Known equivalent mutants (they survive by design): none planted.
#
# The file store's `.cached` scope isn't planted: a second store over the same file reads what the
# first saved, so no test can tell one ModelContainer per file from one per resolution; the scope
# saves a second SQLite connection.
#
# Not planted: EphemeralDataKey handing out a new key on each call. The handle asks for a key once,
# when it opens, and keeps the model actor that holds it, so no caller can tell.
#
# Not planted: the `.cannotSave` thrown when sealing an entry fails. An entry's plaintext is a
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
# Not planted: the sealed plaintext's length, layout-byte and flag guards when it opens, nor the nil
# severity for a code this version doesn't know. The message is authenticated and only this
# version's writer makes one, always 35 bytes, layout 1, flag 0 or 1, severity 0 to 3, so no test
# can reach a message that fails them; they keep a future layout from being misread.
#
# The predicate inside #Predicate can't hold a mutant switch, so the hour range's ends are mutated
# where they are computed instead.
#
# MigraineLog.pins.json beside this file names the tests that caught each mutant; `just mutate`
# writes it, and it is committed. LIMIT, when set, is how many seconds a bundle may run under a
# mutant before it counts as caught (120 by default).

TESTS = ["MigraineLogTests"]

S = "MigraineLogStore.swift"
T = "MigraineLogStorage.swift"
A = "MigraineLogModelActor.swift"
H = "MigraineLogModelActorHandle.swift"
R = "SealedMigraineEntry.swift"
K = "MigraineLogDataKeySource.swift"
F = "FileProtection.swift"
W = "WallClock.swift"
V = "MigraineLogModelActor+RemoveAll.swift"

MUTANTS = [
    # The store and how it is kept.
    Mutant("defaultnotcached", S, ".cached", "Scope.unique as Scope", nth=0),
    # An eager append: it starts keeping the entry as soon as the work is made, and again when the
    # work is executed.
    Mutant("appendeager", S,
           "return DeferredTask { try await handle.modelActor().append(entry) }",
           "let work = DeferredTask { try await handle.modelActor().append(entry) }\nwork.run()\nreturn work",
           mode="stmt"),
    # The mutant before this one writes the append into its new text, so this one's `old` is the
    # second occurrence.
    Mutant("appendskipped", S, "try await handle.modelActor().append(entry)", "_ = try await handle.modelActor()",
           mode="stmt", nth=1),
    # As for the append: an eager removal, then one that never reaches the model actor.
    Mutant("removeeager", S,
           "return DeferredTask { try await handle.modelActor().remove(entry) }",
           "let work = DeferredTask { try await handle.modelActor().remove(entry) }\nwork.run()\nreturn work",
           mode="stmt"),
    Mutant("removeskipped", S, "try await handle.modelActor().remove(entry)", "_ = try await handle.modelActor()",
           mode="stmt", nth=1),
    Mutant("entriesempty", S,
           "return DeferredTask { try await handle.modelActor().entries(in: interval) }",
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
    Mutant("modelactornotkept", H, "state = .opened(modelActor)", "", mode="stmt"),
    Mutant("permanentfailureforgotten", H, "state = .failed(error)", "", mode="stmt"),
    # `true` occurs three times in the handle's file, once for each failure that lasts, in the order
    # missingDataKey, wrongDataKey, cannotUnwrapDataKey; each mutant before keeps its `old` in its
    # else branch and writes a `false` before it, so the count of `true`s doesn't move.
    Mutant("missingkeyforgotten", H, "true", "false", nth=0),
    Mutant("wrongkeyforgotten", H, "true", "false", nth=1),
    Mutant("unwrapfailureforgotten", H, "true", "false", nth=2),
    # The three before this one write a `false` each, so the transient failures' is the fourth.
    Mutant("transientremembered", H, "false", "true", nth=3),
    Mutant("directorynotprotected", H, "url.protectDirectory()", "", mode="stmt"),
    Mutant("openfailureasfetch", H, "throw .cannotOpenStore", "throw .cannotFetch", mode="stmt", nth=0),
    Mutant("filesnotprotected", H, "url.protectStoreFiles()", "", mode="stmt"),
    Mutant("backupnotexcluded", H, "url.excludeStoreFilesFromBackup()", "", mode="stmt"),
    Mutant("recordsunnoticed", H, "first != nil", "false"),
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
    Mutant("madekeynotkept", K, "return try dataKeyStore.makeDataKey()", "return DataKey()", mode="stmt"),
    # The key the other store made between the read and the make isn't read again, so the first save
    # fails as unavailable. `return try dataKeyStore.dataKey()` occurs first for the first read.
    Mutant("madeelsewherenotread", K, "return try dataKeyStore.dataKey()", "throw DataKeyError.alreadyExists",
           mode="stmt", nth=1),
    # The mutants before this one keep every `throw MigraineLogError(error)` in their else branches, so the
    # read again's is still the first.
    Mutant("rereadfailureasmissing", K, "throw MigraineLogError(error)", "throw .missingDataKey", mode="stmt", nth=0),

    # Sealing and opening an entry.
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
    Mutant("idnotsealed", R, "id = entry.id", "id = UUID()", mode="stmt"),
    Mutant("startnotsealed", R, "start = entry.start.timeIntervalSinceReferenceDate", "start = 0", mode="stmt"),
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
    Mutant("insertdropped", A, "modelContext.insert(try SealedMigraineEntry(entry, sealedWith: dataKey))",
           "_ = try SealedMigraineEntry(entry, sealedWith: dataKey)", mode="stmt"),
    Mutant("savedropped", A, "try modelContext.save()", "", mode="stmt"),
    Mutant("rollbackdropped", A, "modelContext.rollback()", "", mode="stmt"),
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
    # Without its `try`, which a ternary can't hold to the right of its condition.
    Mutant("removeidunchecked", A, "record.entry(openedWith: dataKey).id == entry.id", "true"),
    Mutant("notfoundunthrown", A, "guard !matching.isEmpty else { throw .entryNotFound }", "", mode="stmt"),
    Mutant("notfoundasfetch", A, "throw .entryNotFound", "throw .cannotFetch", mode="stmt"),
    Mutant("deletedropped", A, "modelContext.delete(record)", "", mode="stmt"),
    # Each match deleted as it is opened, so a record in the hour that won't open leaves the ones
    # before it pending for the next save.
    Mutant("deletedasopened", A, "matching.append(record)", "matching.append(record)\nmodelContext.delete(record)", mode="stmt"),
    # `try save()` occurs first in the append.
    Mutant("removalunsaved", A, "try save()", "", mode="stmt", nth=1),

    # Removing every entry.
    Mutant("removeallskipped", S, "try await handle.modelActor().removeAll()", "_ = try await handle.modelActor()", mode="stmt"),
    Mutant("removealldeletesnothing", V, "try modelContext.delete(model: SealedMigraineEntry.self)", "", mode="stmt"),
    Mutant("removallerrorasfetch", V, "throw .cannotSave", "throw .cannotFetch", mode="stmt"),

    # The clock entries are dated by.
    Mutant("clockstopped", W, "Date()", "Date(timeIntervalSince1970: 0)"),
]
