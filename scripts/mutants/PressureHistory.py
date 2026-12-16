# Planted bugs for PressureHistory; run with `just mutate PressureHistory`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/PressureHistory/<file>
# (or `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression.
# Every mutant must be caught; one that survives needs a test, or a note here saying why it is
# equivalent to the original.
#
# Known equivalent mutants (they survive by design): none planted.
#
# The file store's `.cached` scope
# isn't planted: a second store over the same file reads what the first saved, so no test can tell
# one ModelContainer per file from one per resolution; the scope saves a second SQLite connection.
#
# Not planted: EphemeralDataKey handing out a new key on each call. The handle asks for a key once,
# when it opens, and keeps the model actor that holds it, so no caller can tell.
#
# Not planted: the `.cannotSave` thrown when sealing a reading fails. A reading's plaintext is a
# fixed layout of bytes, always made, and AES-GCM seals under a 256-bit key with a random nonce only
# fail on a broken random source.
#
# Not planted: the `.cannotOpenStore` thrown when the store opens but its first record can't be
# fetched, and the failures of removing, moving or setting aside a store mid-migration. Each needs SQLite or the
# file system to fail between two calls that just succeeded, which no test can arrange without a
# hook added for tests.
#
# Not planted: the logging in each catch, and the file-protection failures, which only log (a file
# system without protection classes keeps the store working rather than refusing it).
#
# Not planted: the guard that makes a location of both stored degrees or neither in a store written
# in the clear; those versions wrote both or neither, so only a record none wrote could reach it. Nor PressureReading's nil for a
# source this version doesn't know, which only a reading synced in from a later version could reach
# (`sourcelost` below reaches it through a source this version writes wrongly).
#
# Not planted: the order the migration renames a store's files in (main file last when moving a
# copy, first when setting a store aside). It matters only to a crash between two renames, which no
# test can bring about without a hook added for tests; the states such a crash leaves are set up by
# hand instead (aCopyCutShortMovingIntoPlaceIsMovedAgain, anUnfinishedCopyWhereNoStoreIsIsNeverPutInItsPlace).
#
# Not planted: the sealed plaintext's length, layout-byte and flag guards when it opens. The message
# is authenticated and only this version's writer makes one, always 35 bytes, layout 1, flag 0 or 1,
# so no test can reach a message that fails them; they keep a future layout from being misread.
#
# The predicate inside #Predicate can't hold a mutant switch, so the hour range's ends are mutated
# where they are computed instead.
#
# PressureHistory.pins.json beside this file names the tests that caught each mutant; `just mutate`
# writes it, and it is committed. LIMIT, when set, is how many seconds a bundle may run under a
# mutant before it counts as caught (120 by default).

TESTS = ["PressureHistoryTests"]

S = "PressureHistoryStore.swift"
T = "PressureHistoryStorage.swift"
A = "PressureHistoryModelActor.swift"
H = "PressureHistoryModelActorHandle.swift"
R = "SealedPressureReading.swift"
K = "PressureHistoryDataKeySource.swift"
G = "PressureHistoryMigration.swift"
P = "PlaintextPressureReading.swift"
F = "FileProtection.swift"

MUTANTS = [
    # The store and how it is kept.
    Mutant("defaultnotcached", S, ".cached", "Scope.unique as Scope", nth=0),
    # An eager append: it starts keeping the readings as soon as the work is made, and again when
    # the work is executed.
    Mutant("appendeager", S,
           "return DeferredTask { try await handle.modelActor().append(readings) }",
           "let work = DeferredTask { try await handle.modelActor().append(readings) }\nwork.run()\nreturn work",
           mode="stmt"),
    # The mutant before this one writes the append into its new text, so this one's `old` is the
    # second occurrence.
    Mutant("appendskipped", S, "try await handle.modelActor().append(readings)", "_ = try await handle.modelActor()",
           mode="stmt", nth=1),
    Mutant("defaultondisk", T,
           'ModelConfiguration("PressureHistory", isStoredInMemoryOnly: true, cloudKitDatabase: .none)',
           'ModelConfiguration("PressureHistory", url: FileManager.default.temporaryDirectory.appending(path: "Mutant.store"), cloudKitDatabase: .none)'),
    Mutant("fileinmemory", T,
           'ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)',
           'ModelConfiguration("PressureHistory", isStoredInMemoryOnly: true, cloudKitDatabase: .none)'),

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
    Mutant("migrationskipped", H, "try sealPlaintextReadings(at: url)", "", mode="stmt"),
    Mutant("openfailureasfetch", H, "throw .cannotOpenStore", "throw .cannotFetch", mode="stmt", nth=0),
    Mutant("filesnotprotected", H, "url.protectStoreFiles()", "", mode="stmt"),
    Mutant("backupnotexcluded", H, "url.excludeStoreFilesFromBackup()", "", mode="stmt"),
    Mutant("recordsunnoticed", H, "first != nil", "false"),
    Mutant("keyidentifierunchecked", H, "first.keyIdentifier != dataKey.identifier", "false"),
    # Not `.none`: macOS keeps a file asked for `.none` at completeUntilFirstUserAuthentication, so
    # the tests, which run on the Mac, couldn't tell.
    Mutant("weakerprotection", F, "FileProtectionType.completeUntilFirstUserAuthentication", "FileProtectionType.completeUnlessOpen"),
    Mutant("backedup", F, "values.isExcludedFromBackup = true", "values.isExcludedFromBackup = false", mode="stmt"),

    # The data key.
    # `throw PressureHistoryError(error)` occurs three times: reading the key again after the other store
    # made it failed, making a key failed, then reading one failed.
    Mutant("makefailureasmissing", K, "throw PressureHistoryError(error)", "throw .missingDataKey", mode="stmt", nth=1),
    # The mutant before this one keeps its `old` in its else branch, so the read's is still the third.
    Mutant("readfailureasmissing", K, "throw PressureHistoryError(error)", "throw .missingDataKey", mode="stmt", nth=2),
    Mutant("unwrapasunavailable", K, "self = .cannotUnwrapDataKey", "self = .dataKeyUnavailable", mode="stmt"),
    # The mutant before this one writes a `self = .dataKeyUnavailable` ahead of the other cases'.
    Mutant("unavailableasunwrap", K, "self = .dataKeyUnavailable", "self = .cannotUnwrapDataKey", mode="stmt", nth=1),
    Mutant("missingwithrecordsmakes", K, "!sealedReadingsExist", "false"),
    # The two before this one write a `throw .missingDataKey` each after the guard's.
    Mutant("missingasunavailable", K, "throw .missingDataKey", "throw .dataKeyUnavailable", mode="stmt", nth=0),
    Mutant("madekeynotkept", K, "return try dataKeyStore.makeDataKey()", "return DataKey()", mode="stmt"),
    # The key the other store made between the read and the make isn't read again, so the first save
    # fails as unavailable. `return try dataKeyStore.dataKey()` occurs first for the first read.
    Mutant("madeelsewherenotread", K, "return try dataKeyStore.dataKey()", "throw DataKeyError.alreadyExists",
           mode="stmt", nth=1),
    # The mutants before this one keep every `throw PressureHistoryError(error)` in their else branches, so the
    # read again's is still the first.
    Mutant("rereadfailureasmissing", K, "throw PressureHistoryError(error)", "throw .missingDataKey", mode="stmt", nth=0),

    # Sealing and opening a reading.
    Mutant("hourroundedup", R, "(date.timeIntervalSince1970 / 3_600).rounded(.down)", "(date.timeIntervalSince1970 / 3_600).rounded(.up)"),
    Mutant("nanunclamped", R, "if hours.isNaN { return 0 }", "", mode="stmt"),
    Mutant("infinityunclamped", R, "if hours >= Double(Int.max) { return .max }", "", mode="stmt"),
    Mutant("minusinfinityunclamped", R, "if hours <= Double(Int.min) { return .min }", "", mode="stmt"),
    Mutant("hournotkept", R, "self.hour = hour", "", mode="stmt"),
    Mutant("keyidentifiernotkept", R, "keyIdentifier = dataKey.identifier", "", mode="stmt"),
    Mutant("readingkeyunchecked", R, "keyIdentifier == dataKey.identifier", "true"),
    # `throw .damagedReading` occurs first where a sealed reading fails to open.
    Mutant("damagedaswrongkey", R, "throw .damagedReading", "throw .wrongDataKey", mode="stmt", nth=0),
    Mutant("hourunauthenticated", R,
           "Data([UInt8(Data.authenticationLabel.count)]) + Data.authenticationLabel + Int64(hour).bigEndianBytes",
           "Data([UInt8(Data.authenticationLabel.count)]) + Data.authenticationLabel"),
    Mutant("labellengthunprefixed", R,
           "Data([UInt8(Data.authenticationLabel.count)]) + Data.authenticationLabel + Int64(hour).bigEndianBytes",
           "Data.authenticationLabel + Int64(hour).bigEndianBytes"),
    Mutant("sealedunconverted", R, "reading.pressure.converted(to: .kilopascals).value", "reading.pressure.value"),
    Mutant("timestampnotsealed", R, "timestamp = reading.timestamp.timeIntervalSinceReferenceDate", "timestamp = 0", mode="stmt"),
    Mutant("sourcelost", R, "source = reading.source.code", "source = 0", mode="stmt"),
    Mutant("locationnotsealed", R, "location = reading.location", "location = nil", mode="stmt"),
    Mutant("layoutwrong", R, "Data([Self.layout])", "Data([2])"),
    Mutant("locationflagnotsealed", R, "location == nil ? 0 : 1", "0"),
    Mutant("latitudenotsealed", R, "(location?.latitude ?? 0).bigEndianBytes", "Double(0).bigEndianBytes"),
    Mutant("longitudenotsealed", R, "(location?.longitude ?? 0).bigEndianBytes", "Double(0).bigEndianBytes"),
    Mutant("littleendian", R, "withUnsafeBytes(of: bigEndian) { Data($0) }", "withUnsafeBytes(of: littleEndian) { Data($0) }"),
    Mutant("sourcecodechanged", R, "self = .barometer", "return nil", mode="stmt"),
    Mutant("weathercodelost", R, "self = .weather", "return nil", mode="stmt"),
    Mutant("weatherreadasbarometer", R, "self = .weather", "self = .barometer", mode="stmt"),
    Mutant("openedwrongunit", R, "UnitPressure.kilopascals", "UnitPressure.hectopascals"),
    Mutant("timestampopenedwrong", R, "Date(timeIntervalSinceReferenceDate: plaintext.timestamp)",
           "Date(timeIntervalSince1970: plaintext.timestamp)"),
    Mutant("locationnotopened", R, "bytes[18] == 1", "false"),
    Mutant("latitudeopenedaslongitude", R, "Double(bigEndian: bytes[19 ..< 27])", "Double(bigEndian: bytes[27 ..< 35])"),
    Mutant("pressureopenedastime", R, "kilopascals = Double(bigEndian: bytes[1 ..< 9])", "kilopascals = Double(bigEndian: bytes[9 ..< 17])", mode="stmt"),

    # Reading and writing through the model actor.
    Mutant("insertdropped", A, "modelContext.insert(reading)", "", mode="stmt"),
    Mutant("savedropped", A, "try modelContext.save()", "", mode="stmt"),
    Mutant("rollbackdropped", A, "modelContext.rollback()", "", mode="stmt"),
    Mutant("saveerrorasfetch", A, "throw .cannotSave", "throw .cannotFetch", mode="stmt"),
    # The mutant before this one writes a `throw .cannotFetch` above the fetch's own.
    Mutant("fetcherrorassave", A, "throw .cannotFetch", "throw .cannotSave", mode="stmt", nth=1),
    Mutant("firsthourlate", A, "SealedPressureReading.hour(of: start)", "SealedPressureReading.hour(of: start) + 1"),
    Mutant("lasthourearly", A, "SealedPressureReading.hour(of: end)", "SealedPressureReading.hour(of: end) - 1"),
    # The first of each pair keeps its `old` in the else branch, so the second finds it once.
    Mutant("startexclusive", A, "$0.timestamp >= start", "$0.timestamp > start"),
    Mutant("startignored", A, "$0.timestamp >= start", "true"),
    Mutant("endexclusive", A, "$0.timestamp <= end", "$0.timestamp < end"),
    Mutant("endignored", A, "$0.timestamp <= end", "true"),
    Mutant("unsorted", A, "$0.timestamp < $1.timestamp", "false"),

    # Sealing a store written in the clear.
    Mutant("plaintextunnoticed", G, 'if entities["StoredPressureReading"] != nil { return .plaintext }', "", mode="stmt"),
    Mutant("sealedunnoticed", G, 'if entities["SealedPressureReading"] != nil { return .sealed }', "", mode="stmt"),
    # `throw .cannotOpenStore` first occurs in reading a store's model.
    Mutant("unreadableasmissing", G, "throw .cannotOpenStore", "return .missing", mode="stmt", nth=0),
    Mutant("copyunnoticed", G, "copy.storeModel() == .sealed", "false"),
    Mutant("unfinishedkept", G, "try unfinished.removeStore()", "", mode="stmt"),
    Mutant("setasidekept", G, "try setAside.removeStore()", "", mode="stmt", nth=0),
    # `try copy.removeStore()` occurs twice: clearing a stale copy before writing one, then at the end.
    Mutant("stalecopykept", G, "try copy.removeStore()", "", mode="stmt", nth=0),
    # The mutant before this one keeps its `old` in its else branch, so the last is still the second.
    Mutant("copyleftbehind", G, "try copy.removeStore()", "", mode="stmt", nth=1),
    Mutant("migrationkeyforrecords", G, "dataKeys.dataKey(sealedReadingsExist: false)", "dataKeys.dataKey(sealedReadingsExist: true)"),
    Mutant("copynotwritten", G, "try unfinished.write(readings, sealedWith: dataKey)", "", mode="stmt"),
    Mutant("copynotfinished", G, "try unfinished.moveStore(to: copy)", "", mode="stmt"),
    Mutant("copyunsaved", G, "try context.save()", "", mode="stmt"),
    Mutant("copyfieldsdropped", G, "reading.insert(into: context)", "", mode="stmt"),
    Mutant("copysealedcleared", G, 'record.setValue(sealed, forKey: "sealed")', "", mode="stmt"),
    # Not planted: leaving out `try coordinator.remove(store)`. The coordinator is local, so the
    # store still closes when the write returns; what `remove` adds is closing before then, in an
    # order a test reaching the migration through the store can't observe (MT-44).
    # `try url.discardStore(through: setAside)` and `try copy.moveStore(to: url)` occur twice each:
    # after sealing, then for a copy left behind.
    Mutant("plaintextnotremoved", G, "try url.discardStore(through: setAside)", "", mode="stmt", nth=0),
    Mutant("straysuncleared", G, "try url.discardStore(through: setAside)", "", mode="stmt", nth=1),
    Mutant("copynotmovedin", G, "try copy.moveStore(to: url)", "", mode="stmt", nth=0),
    Mutant("partialcopynotmovedin", G, "try copy.moveStore(to: url)", "", mode="stmt", nth=1),
    # Moving the main file only, or setting it aside only, leaves the rest behind.
    Mutant("movesmainonly", G, "zip(storeFiles, destination.storeFiles).reversed()", "Array(zip(storeFiles.prefix(1), destination.storeFiles))"),
    Mutant("setsmainasideonly", G, "zip(storeFiles, setAside.storeFiles)", "zip(Array(storeFiles.prefix(1)), setAside.storeFiles)"),
    Mutant("setasidenotremoved", G, "try setAside.removeStore()", "", mode="stmt", nth=1),
    Mutant("walandshmforgotten", G, '["", "-wal", "-shm"]', '[""]'),
    Mutant("copynotsaved", G, "try context.save()", "", mode="stmt"),
    Mutant("filesleftbehind", G, "try FileManager.default.removeItem(at: file)", "", mode="stmt"),
    Mutant("plaintextwrongunit", P, "UnitPressure.kilopascals", "UnitPressure.hectopascals"),
    Mutant("plaintexttimestamplost", P, "stored.timestamp", "Date(timeIntervalSince1970: 0)"),
    Mutant("plaintextlocationlost", P, "Coordinate(latitude: stored.latitude, longitude: stored.longitude)", "nil"),
]
