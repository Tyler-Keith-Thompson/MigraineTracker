# Planted bugs for PressureHistory; run with `just mutate PressureHistory`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/PressureHistory/<file>
# (or `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression.
# Every mutant must be caught; one that survives needs a test, or a note here saying why it is
# equivalent to the original.
#
# Not planted: the sync's check that a received reading is the barometer's before an hour's
# summary passes it over, and its count of the barometer's readings held in an hour: a weather
# reading carries no device family, so both already leave it out by its family alone.
#
# Not planted: DeviceFamily's sealed codes (`code`), a switch expression a schema can't wrap; the
# family round trips through the file (eachReadingsFamilyComesBackFromTheFileAndAWeatherReadingHasNone)
# and opens by hand-laid codes, so a wrong code fails one or the other. Nor the summed-up hour's
# family passed to the summary (`takenOn:`) or HourlyPressure's reading's (`deviceFamily:`), each an
# argument label no schema can wrap; the iPad-only hour's summary and the entries' family rule pin
# them.
#
# Not planted: the read's leniency with the hour either side of a page (a neighbouring record
# under a key this device doesn't hold, or one that doesn't open, passed over). Only a neighbouring
# hour holding such a record beside an iPhone's fix an iPad's entry needs tells it apart from
# losing the whole neighbouring hour, and a page's own records under a missing key still throw.
#
# Known equivalent mutants (they survive by design): readingkeyunchecked, summaryreadkeyunchecked
# and wrongkeyskipped. The actor reads the key every record names before it opens any
# (keys(identifiedBy:)), throwing wrongDataKey for one this device doesn't hold, and opens each with
# the key it names; so a record's own check that it was given the key it names can't fail through
# any caller, nor can opened(_:with:) relay that failure. Both stay as guards should another caller
# pass a record another key.
#
# The file store's `.cached` scope
# isn't planted: a second store over the same file reads what the first saved, so no test can tell
# one ModelContainer per file from one per resolution; the scope saves a second SQLite connection.
#
# Not planted: EphemeralDataKey handing out a new key on each call. The handle asks for a key once,
# when it opens, and keeps the model actor that holds it, so no caller can tell.
#
# Not planted: EphemeralDataKey's heldDataKey() giving nil. An in-memory store that holds nothing
# then answers every read as empty without opening, as it does opened, and the first write opens it
# under the same key, so no caller can tell.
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
# Not planted: the sealed plaintext's location flag guard when it opens. The message is
# authenticated and only the app's writers make one, always with a flag of 0 or 1. Its length,
# layout-byte and conditions guards are planted: PressureHistoryWeatherConditionsTests seals layouts
# no version writes by hand, as it seals layout 1's.
#
# The predicate inside #Predicate can't hold a mutant switch, so the hour range's ends are mutated
# where they are computed instead.
#
# Not planted: the `.cannotFetch` thrown when a page's records can't be fetched once the next filed
# hour was found in the same store, which needs SQLite to fail between two calls; the rollback after
# a summary that can't be sealed (as for `.cannotSave` when sealing a reading, above); the sealed
# summary's length, layout-byte and flag guards (as for readings); the summaries' own label, as a
# summary's bytes put in a reading's place, or a reading's in a summary's, already fail their
# length checks; that the sealing migration writes its copy with both models, as a copy of the
# readings' model alone opens by lightweight migration all the same; and the early return when a
# compaction page changes nothing, which only skips a save of no changes.
#
# Not planted: the forecast's source code, 3, written. The store refuses a forecast before it seals
# anything, so this version never writes the code. Reading it is planted (`forecastcoderead`): a
# record naming 3 is left unread like one of an unknown source, which the tests of unknown sources
# pin with both 3 and 4.
#
# Not planted: a reading's and a summary's new name when they are sealed. A record without a name
# is named before it goes out (unnamedreadingsent, unnamedsummarysent).
#
# PressureHistory.pins.json beside this file names the tests that caught each mutant; `just mutate`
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
TESTS = ["PressureHistoryTests"]

S = "PressureHistoryStore.swift"
T = "PressureHistoryStorage.swift"
A = "PressureHistoryModelActor.swift"
H = "PressureHistoryModelActorHandle.swift"
R = "SealedPressureReading.swift"
RF = "SealedPressureReading+Fields.swift"
SC = "PressureSource+SealedCode.swift"
J = "PressureHistoryModelActor+Sync.swift"
K = "PressureHistoryDataKeySource.swift"
G = "PressureHistoryMigration.swift"
P = "PlaintextPressureReading.swift"
F = "FileProtection.swift"
O = "OncePerMinute.swift"
D = "DayPages.swift"
E = "PressureHistoryEntry.swift"
Y = "HourlyPressure.swift"
Q = "SealedHourlyPressure.swift"
C = "PressureHistoryModelActor+Compaction.swift"
V = "PressureHistoryModelActor+RemoveAll.swift"
MK = "RecordsUnderMissingKeys.swift"

# The append's work, whole, as the store returns it.
APPEND_WORK = """DeferredTask {
            // Checked before the store is opened, so the refusal doesn't wait on the disk or the
            // Keychain, and is the same whatever state they're in.
            guard !readings.contains(where: { $0.source == .forecast }) else {
                throw PressureHistoryError.forecastNotKept
            }
            defer { changes.advance() }
            try await handle.modelActor().append(readings)
        }"""

# The guard before removeAll(), markSynced(_:) and markAllUnsynced(), which a store holding nothing,
# with no key held, ends at.
NO_KEY_GUARD = "guard let modelActor = try await handle.modelActorWithoutMakingAKey() else { return }"

MUTANTS = [
    # The store and how it is kept.
    Mutant("defaultnotcached", S, ".cached", "Scope.unique as Scope", nth=0),
    # An eager append: it starts keeping the readings as soon as the work is made, and again when
    # the work is executed.
    Mutant("appendeager", S, "return " + APPEND_WORK, "let work = " + APPEND_WORK + "\nwork.run()\nreturn work", mode="stmt"),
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
    Mutant("modelactornotkept", H, "state = .opened(modelActor)", "", mode="stmt", nth=0),
    Mutant("permanentfailureforgotten", H, "state = .failed(error)", "", mode="stmt"),
    # `true` occurs four times in the handle's file: the sealed records a read without making a key
    # tells of, then once for each failure that lasts, in the order missingDataKey, wrongDataKey,
    # cannotUnwrapDataKey; each mutant before keeps its `old` in its else branch and writes a `false`
    # before it, so the count of `true`s doesn't move.
    Mutant("missingkeyforgotten", H, "true", "false", nth=1),
    Mutant("wrongkeyforgotten", H, "true", "false", nth=2),
    Mutant("unwrapfailureforgotten", H, "true", "false", nth=3),
    # The three before this one write a `false` each, so the transient failures' is the fourth.
    Mutant("transientremembered", H, "false", "true", nth=3),
    Mutant("directorynotprotected", H, "url.protectDirectory()", "", mode="stmt"),
    Mutant("migrationskipped", H, "try sealPlaintextReadings(at: url)", "", mode="stmt"),
    Mutant("openfailureasfetch", H, "throw .cannotOpenStore", "throw .cannotFetch", mode="stmt", nth=0),
    Mutant("filesnotprotected", H, "url.protectStoreFiles()", "", mode="stmt"),
    Mutant("backupnotexcluded", H, "url.excludeStoreFilesFromBackup()", "", mode="stmt"),
    Mutant("recordsunnoticed", H, "!keyIdentifiers.isEmpty", "false"),
    # Reading without making a key: the store opened for a read is kept too; a store holding sealed
    # records still needs the key kept, never a new one, and throws without it; one holding none
    # opens only under a key held, and gives nothing otherwise. `state = .opened(modelActor)` occurs
    # first in modelActor(); `store.holdsRecords` first in its key.
    Mutant("readmodelactornotkept", H, "state = .opened(modelActor)", "", mode="stmt", nth=1),
    Mutant("readsealedasempty", H, "store.holdsRecords", "false", nth=1),
    # The four mutants before the handle's other `true`s keep it the first.
    Mutant("readsealedmakeskey", H, "true", "false", nth=0),
    Mutant("reademptymakeskey", H, "dataKeys.heldDataKey()", "dataKeys.dataKey(sealedReadingsExist: false, for: .background)"),
    # `return nil` occurs first where no key is held.
    Mutant("reademptythrows", H, "return nil", "throw .dataKeyUnavailable", mode="stmt", nth=0),
    Mutant("keyidentifierunchecked", H, "_ = try dataKeys.dataKey(identifiedBy: identifier)", "", mode="stmt"),
    Mutant("summarykeyunchecked", H, "context.fetch(readings).map(\\.keyIdentifier) + context.fetch(summaries).map(\\.keyIdentifier)",
           "context.fetch(readings).map(\\.keyIdentifier)"),
    Mutant("summariesnotinschema", T, "[SealedPressureReading.self, SealedHourlyPressure.self]", "[SealedPressureReading.self]"),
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
    Mutant("madekeynotkept", K, "return try dataKeyStore.makeDataKey(for: purpose)", "return DataKey()", mode="stmt"),
    # A reading is kept by the app on its own: it waits on a held creation gate. The first
    # `.background` is the one the store opens with for a read or an append.
    Mutant("readingpassesgate", H, ".background", "DataKeyCreationGate.Purpose.personLogged", nth=0),
    # The key the other store made between the read and the make isn't read again, so the first save
    # fails as unavailable. `return try dataKeyStore.dataKey()` occurs first for the first read.
    Mutant("madeelsewherenotread", K, "return try dataKeyStore.dataKey()", "throw DataKeyError.alreadyExists",
           mode="stmt", nth=1),
    # The mutants before this one keep every `throw PressureHistoryError(error)` in their else branches, so the
    # read again's is still the first.
    Mutant("rereadfailureasmissing", K, "throw PressureHistoryError(error)", "throw .missingDataKey", mode="stmt", nth=0),
    # The key held, never made: none kept is nil, a key that can't be read throws as ever, and the
    # one kept is the one given. `throw PressureHistoryError(error)` occurs a fifth time there, and
    # `return try dataKeyStore.dataKey()` a third.
    Mutant("heldmissingasunavailable", K, "return nil", "throw .dataKeyUnavailable", mode="stmt"),
    Mutant("heldfailureasnone", K, "throw PressureHistoryError(error)", "return nil", mode="stmt", nth=4),
    Mutant("heldkeynotkept", K, "return try dataKeyStore.dataKey()", "return DataKey()", mode="stmt", nth=2),

    # Sealing and opening a reading.
    Mutant("hourroundedup", R, "(date.timeIntervalSince1970 / 3_600).rounded(.down)", "(date.timeIntervalSince1970 / 3_600).rounded(.up)"),
    Mutant("nanunclamped", R, "if hours.isNaN { return 0 }", "", mode="stmt"),
    Mutant("infinityunclamped", R, "if hours >= Double(Int.max) { return .max }", "", mode="stmt"),
    Mutant("minusinfinityunclamped", R, "if hours <= Double(Int.min) { return .min }", "", mode="stmt"),
    Mutant("hournotkept", R, "self.hour = hour", "", mode="stmt"),
    Mutant("keyidentifiernotkept", R, "keyIdentifier = dataKey.identifier", "", mode="stmt"),
    Mutant("readingkeyunchecked", R, "keyIdentifier == dataKey.identifier", "true"),
    # `throw .damaged` occurs first where a sealed reading fails to open.
    Mutant("damagedaswrongkey", R, "throw .damaged", "throw .wrongDataKey", mode="stmt", nth=0),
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
    Mutant("layoutwrong", R, "Data([Self.layout])", "Data([Self.layoutWithoutAirQuality])"),
    Mutant("layoutonerefused", R, "isWithoutAirQuality\n                || isWithoutConditions", "isWithoutAirQuality"),
    Mutant("layouttworefused", R, "isWithoutAirQuality\n                || isWithoutConditions", "isWithoutConditions"),
    Mutant("layouttwoairlengthunchecked", R, "bytes.count == Self.byteCountWithoutAirQuality", "true"),
    Mutant("layouttwoairbyteunchecked", R, "bytes.first == Self.layoutWithoutAirQuality", "true"),
    Mutant("layoutonelengthunchecked", R, "bytes.count == Self.byteCountWithoutConditions", "true"),
    Mutant("layoutonebyteunchecked", R, "bytes.first == Self.layoutWithoutConditions", "true"),
    # The current layout's checks come first; their text is also the start of layout 2's and 1's.
    Mutant("layouttwobyteunchecked", R, "bytes.first == Self.layout", "true", nth=0),
    Mutant("layouttwolengthunchecked", R, "bytes.count == Self.byteCount", "true", nth=0),
    Mutant("conditionsnotopened", R, "isWithoutConditions ? nil : Self.conditions(bytes[35 ..< 101])", "nil"),
    # The air quality's checks come first in the file, then the conditions'.
    Mutant("conditionsflagunchecked", RF, "flag <= 1", "true", nth=1),
    Mutant("absentconditionspresent", RF, "flag == 1 || presence == 0", "true", nth=1),
    Mutant("conditionsnotsealed", R, "conditions = reading.conditions?.sealedValues", "conditions = nil", mode="stmt"),
    Mutant("conditionsflagalwaysset", RF, "conditions == nil ? 0 : 1", "1"),
    Mutant("presencereversed", RF, "$0 | UInt8(0x80) >> $1.offset", "$0 | UInt8(0x01) << $1.offset"),
    Mutant("presenceignored", RF, "presence & (UInt8(0x80) >> index) == 0", "false"),
    # The conditions' bytes are written before the air quality's, and read after them.
    Mutant("conditionvalueslost", RF, "$0 + ($1 ?? 0).bigEndianBytes", "$0 + Double(0).bigEndianBytes", nth=0),
    Mutant("conditionvalueoffset", RF, "values + index * 8 ..< values + index * 8 + 8", "values + index * 8 + 1 ..< values + index * 8 + 9"),
    Mutant("temperaturesealedasapparent", R, "temperature?.converted(to: .celsius).value", "apparentTemperature?.converted(to: .celsius).value"),
    # The mutant before this one leaves the temperature's text once, in its original branch.
    Mutant("temperaturesealedinfahrenheit", R, "temperature?.converted(to: .celsius).value", "temperature?.converted(to: .fahrenheit).value"),
    Mutant("windsealedinmeterspersecond", R, "windSpeed?.converted(to: .kilometersPerHour).value", "windSpeed?.converted(to: .metersPerSecond).value"),
    Mutant("precipitationsealedininches", R, "precipitation?.converted(to: .millimeters).value", "precipitation?.converted(to: .inches).value"),
    # The conditions' values are opened before the air quality's.
    Mutant("dewpointopenedastemperature", R, "values[2]", "values[0]", nth=0),
    Mutant("gustsopenedaswind", R, "values[5]", "values[4]", nth=0),
    Mutant("cloudopenedashumidity", R, "values[7]", "values[1]", nth=0),
    Mutant("conditionsnotread", R, "plaintext.conditions.map(WeatherConditions.init(sealedValues:))", "nil"),
    Mutant("airqualitynotopened", R, "Self.airQuality(bytes[101 ..< 192])", "nil"),
    Mutant("airflagunchecked", RF, "flag <= 1", "true", nth=0),
    Mutant("absentairqualitypresent", RF, "flag == 1 || presence == 0", "true", nth=0),
    Mutant("unusedairbitsaccepted", RF, "presence & unused == 0", "true"),
    Mutant("airqualitynotsealed", R, "airQuality = reading.airQuality?.sealedValues", "airQuality = nil", mode="stmt"),
    Mutant("airflagalwaysset", RF, "airQuality == nil ? 0 : 1", "1"),
    Mutant("widepresencereversed", RF, "$0 | UInt16(0x8000) >> $1.offset", "$0 | UInt16(0x0001) << $1.offset"),
    Mutant("widepresenceignored", RF, "presence & (UInt16(0x8000) >> index) != 0", "true"),
    # conditionvalueslost leaves the conditions' copy once, before the air quality's.
    Mutant("airvalueslost", RF, "$0 + ($1 ?? 0).bigEndianBytes", "$0 + Double(0).bigEndianBytes", nth=1),
    # The air quality's start comes before the conditions' range, which holds the same text twice.
    Mutant("airvalueoffset", RF, "values + index * 8", "values + index * 8 + 1", nth=0),
    Mutant("airvaluesstart", RF, "bytes.startIndex + 3", "bytes.startIndex + 4"),
    # dewpointopenedastemperature leaves the conditions' copy once, before the air quality's.
    Mutant("ozoneopenedasnitrogendioxide", R, "values[2]", "values[3]", nth=1),
    Mutant("ragweedopenedasolive", R, "values[10]", "values[9]"),
    Mutant(
        "airsealedorder",
        R,
        "[pm25, pm10, ozone, nitrogenDioxide, usAirQualityIndex, alderPollen, birchPollen, grassPollen, mugwortPollen, olivePollen, ragweedPollen]",
        "[pm25, ozone, pm10, nitrogenDioxide, usAirQualityIndex, alderPollen, birchPollen, grassPollen, mugwortPollen, olivePollen, ragweedPollen]",
    ),
    Mutant("airqualitynotread", R, "plaintext.airQuality.map(AirQuality.init(sealedValues:))", "nil"),
    Mutant("locationflagnotsealed", R, "location == nil ? 0 : 1", "0"),
    Mutant("latitudenotsealed", R, "(location?.latitude ?? 0).bigEndianBytes", "Double(0).bigEndianBytes"),
    Mutant("longitudenotsealed", R, "(location?.longitude ?? 0).bigEndianBytes", "Double(0).bigEndianBytes"),
    Mutant("littleendian", "BigEndianBytes.swift", "withUnsafeBytes(of: bigEndian) { Data($0) }", "withUnsafeBytes(of: littleEndian) { Data($0) }"),
    Mutant("sourcecodechanged", SC, "self = .barometer", "return nil", mode="stmt"),
    Mutant("weathercodelost", SC, "self = .weather", "return nil", mode="stmt"),
    # The forecast's code read as the forecast. The two mutants before this one each write a
    # `return nil` of their own, so the decode's default is the sixth.
    Mutant("forecastcoderead", SC, "return nil", "if code == 3 { self = .forecast } else { return nil }", mode="stmt", nth=2),
    Mutant("weatherreadasbarometer", SC, "self = .weather", "self = .barometer", mode="stmt"),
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
    # `throw .cannotFetch` occurs first in the append mutant above, then where the next filed hour
    # is looked up, which a store that can't be read fails first.
    Mutant("nexthourerrorassave", A, "throw .cannotFetch", "throw .cannotSave", mode="stmt", nth=1),
    Mutant("firsthourlate", A, "SealedPressureReading.hour(of: interval.start)", "SealedPressureReading.hour(of: interval.start) + 1"),
    Mutant("lasthourearly", A, "SealedPressureReading.hour(of: interval.end)", "SealedPressureReading.hour(of: interval.end) - 1"),
    # The first of each pair keeps its `old` in the else branch, so the second finds it once.
    Mutant("startexclusive", A, "$0.timestamp >= interval.start", "$0.timestamp > interval.start"),
    Mutant("startignored", A, "$0.timestamp >= interval.start", "true"),
    Mutant("endexclusive", A, "$0.timestamp <= interval.end", "$0.timestamp < interval.end"),
    Mutant("endignored", A, "$0.timestamp <= interval.end", "true"),
    Mutant("unsorted", A, "$0.timestamp < $1.timestamp", "false"),
    Mutant("summariesunread", A, "summaries.map { PressureHistoryEntry.hourly($0.value) }", "[PressureHistoryEntry]()"),
    Mutant("summaryhoursunfound", A, "modelContext.fetch(readings).map(\\.hour) + modelContext.fetch(summaries).map(\\.hour)",
           "modelContext.fetch(readings).map(\\.hour)"),
    Mutant("latestfiledhourfirst", A, "hours.min()", "hours.max()"),
    Mutant("damagedfailsrange", A, 'logger.notice("A damaged record was skipped")', "throw .cannotFetch", mode="stmt"),
    Mutant("wrongkeyskipped", A, "throw .wrongDataKey", "continue", mode="stmt"),
    Mutant("compactskipped", S, "try await handle.modelActorWithoutMakingAKey()?.compact(now: now) ?? .unchanged", "PressureHistoryCompaction.unchanged"),

    # Paging the hour index.
    Mutant("pagesuncancellable", D, "try Task.checkCancellation()", "", mode="stmt"),
    Mutant("pagesshort", D, "DayPages.hoursPerPage - 1", "DayPages.hoursPerPage - 2"),
    Mutant("overflowignored", D, "!overflow && span < DayPages.hoursPerPage", "span < DayPages.hoursPerPage"),
    # The mutant before this one writes a `span < DayPages.hoursPerPage` ahead of the original's.
    Mutant("pagesoverrun", D, "span < DayPages.hoursPerPage", "span < 0", nth=1),
    Mutant("pagesoverlap", D, "end + 1 ... hours.upperBound", "end ... hours.upperBound"),
    Mutant("pagesstopearly", D, "end < hours.upperBound", "false"),

    # The recorder's cap.
    Mutant("minuteforgotten", O, "lastMinute = minute", "", mode="stmt"),
    Mutant("admitsall", O, "minute != lastMinute", "true"),
    Mutant("minuteasseconds", O, "(date.timeIntervalSince1970 / 60).rounded(.down)", "date.timeIntervalSince1970.rounded(.down)"),
    Mutant("minuteroundedup", O, "(date.timeIntervalSince1970 / 60).rounded(.down)", "(date.timeIntervalSince1970 / 60).rounded(.up)"),
    Mutant("minutenanunclamped", O, "if minutes.isNaN { return 0 }", "", mode="stmt"),
    Mutant("minuteinfinityunclamped", O, "if minutes >= Double(Int.max) { return .max }", "", mode="stmt"),
    Mutant("minuteminusinfinityunclamped", O, "if minutes <= Double(Int.min) { return .min }", "", mode="stmt"),

    # Entries and summaries as values.
    Mutant("entrytimeshifted", E, "hourly.start", "hourly.start.addingTimeInterval(1)"),
    Mutant("meanreadinglate", Y, "PressureReading(pressure: mean, timestamp: start, source: source, location: location, deviceFamily: deviceFamily)",
           "PressureReading(pressure: mean, timestamp: start.addingTimeInterval(1), source: source, location: location, deviceFamily: deviceFamily)"),
    Mutant("meanreadingminimum", Y, "PressureReading(pressure: mean, timestamp: start, source: source, location: location, deviceFamily: deviceFamily)",
           "PressureReading(pressure: minimum, timestamp: start, source: source, location: location, deviceFamily: deviceFamily)"),

    # Sealing and opening a summary.
    Mutant("summaryhournotkept", Q, "self.hour = hour", "", mode="stmt"),
    Mutant("summarykeyidentifiernotkept", Q, "keyIdentifier = dataKey.identifier", "", mode="stmt"),
    Mutant("summaryreadkeyunchecked", Q, "keyIdentifier == dataKey.identifier", "true"),
    Mutant("summarydamagedaswrongkey", Q, "throw .damaged", "throw .wrongDataKey", mode="stmt", nth=0),
    Mutant("summaryhourunauthenticated", Q,
           "Data([UInt8(Data.hourlyAuthenticationLabel.count)]) + Data.hourlyAuthenticationLabel + Int64(hour).bigEndianBytes",
           "Data([UInt8(Data.hourlyAuthenticationLabel.count)]) + Data.hourlyAuthenticationLabel"),
    Mutant("summarymeanlost", Q, "mean = hourly.mean.converted(to: .kilopascals).value", "mean = 0", mode="stmt"),
    Mutant("summarymaximumasminimum", Q, "maximum = hourly.maximum.converted(to: .kilopascals).value",
           "maximum = hourly.minimum.converted(to: .kilopascals).value", mode="stmt"),
    Mutant("summaryminimumopenedasmaximum", Q, "minimum = Double(bigEndian: bytes[9 ..< 17])", "minimum = Double(bigEndian: bytes[17 ..< 25])", mode="stmt"),
    Mutant("summarycountlost", Q, "count = UInt64(clamping: hourly.count)", "count = 0", mode="stmt"),
    Mutant("summarysourcelost", Q, "source = hourly.source.code", "source = 0", mode="stmt"),
    Mutant("summarylocationnotsealed", Q, "location = hourly.location", "location = nil", mode="stmt"),
    Mutant("summarylocationnotopened", Q, "bytes[34] == 1", "false"),
    Mutant("summarystartwrong", Q, "Date(timeIntervalSince1970: Double(hour) * 3_600)", "Date(timeIntervalSince1970: Double(hour) * 3_600 + 1)"),

    # Compaction.
    Mutant("keptlonger", C, "90 * 24 * 3_600", "91 * 24 * 3_600"),
    Mutant("boundaryhoursummedup", C, "hour < summedUpBefore", "hour <= summedUpBefore"),
    Mutant("thinnednotremoved", C, "thinning.removed.forEach { modelContext.delete($0.record) }", "", mode="stmt"),
    Mutant("thinnednotcounted", C, "thinning.removed.count", "0"),
    Mutant("weathersummedup", C, "thinning.kept.filter { $0.value.source == .barometer }", "thinning.kept"),
    Mutant("summedupnotremoved", C, "barometer.forEach { modelContext.delete($0.record) }", "", mode="stmt"),
    Mutant("earliersummarieskept", C, "earlier.forEach { modelContext.delete($0.record) }", "", mode="stmt"),
    Mutant("summarynotinserted", C, "modelContext.insert(try SealedHourlyPressure(summary, filedIn: hour, sealedWith: dataKey))", "", mode="stmt"),
    Mutant("duplicatesummariesunmerged", C, "!barometer.isEmpty || earlier.count > 1", "!barometer.isEmpty"),
    Mutant("everyhourrewritten", C, "!barometer.isEmpty || earlier.count > 1", "true"),
    Mutant("compactionunsaved", C, "try modelContext.save()", "", mode="stmt"),
    Mutant("compactionrollbackdropped", C, "modelContext.rollback()", "", mode="stmt", nth=1),
    Mutant("compactionsaveerrorasfetch", C, "throw .cannotSave", "throw .cannotFetch", mode="stmt"),
    Mutant("latestkept", C, "$0.thinningOrder.precedes($1.thinningOrder)", "$1.thinningOrder.precedes($0.thinningOrder)"),
    Mutant("unlocatedkeptfirst", C, "location == nil ? 1 : 0", "location == nil ? 0 : 1"),
    Mutant("conditionsnotpreferred", C, "conditions == nil ? 1 : 0", "0"),
    Mutant("conditionsunordered", C, "(conditions ?? []).flatMap { [$0 == nil ? 1 : 0, $0 ?? 0] }", "[]"),
    # The mutant before this one leaves the pair once, in its original branch.
    Mutant("absentconditionfirst", C, "[$0 == nil ? 1 : 0, $0 ?? 0]", "[0, $0 ?? 0]", nth=0),
    Mutant("conditionsnotcompared", C, "value.conditions?.sealedValues", "nil"),
    Mutant("airqualitynotpreferred", C, "airQuality == nil ? 1 : 0", "0"),
    Mutant("airqualityunordered", C, "(airQuality ?? []).flatMap { [$0 == nil ? 1 : 0, $0 ?? 0] }", "[]"),
    Mutant("airqualitynotcompared", C, "value.airQuality?.sealedValues", "nil"),
    Mutant("latitudetieignored", C, "location?.latitude ?? 0", "0"),
    Mutant("longitudetieignored", C, "location?.longitude ?? 0", "0"),
    Mutant("tiebreaknotstrict", C, "!other.isTotallyOrdered(belowOrEqualTo: self)", "true"),
    Mutant("nonfinitereadingscompacted", C, "readings.filter(\\.value.hasFinitePressure)", "readings"),
    Mutant("nonfinitesummariesmerged", C, "$0.value.source == .barometer && $0.value.hasFiniteFigures", "$0.value.source == .barometer"),
    Mutant("nonfinitemeanunchecked", C, "[mean, minimum, maximum]", "[minimum, maximum]"),
    Mutant("minuteignored", C, "minute = OncePerMinute.minute(of: reading.timestamp)", "minute = 0", mode="stmt"),
    Mutant("sourceignored", C, "source = reading.source", "source = .barometer", mode="stmt"),
    Mutant("meanunweighted", C, "$1.mean.converted(to: .kilopascals).value * Double($1.count)", "$1.mean.converted(to: .kilopascals).value"),
    Mutant("countwithoutearlier", C, "readings.count + earlier.reduce(0) { $0 + $1.count }", "readings.count"),
    Mutant("minimumwithoutearlier", C, "pressures + earlier.map { $0.minimum.converted(to: .kilopascals).value }", "pressures"),
    Mutant("maximumwithoutearlier", C, "pressures + earlier.map { $0.maximum.converted(to: .kilopascals).value }", "pressures"),
    Mutant("earlierlocationignored", C, "earlier.lazy.compactMap(\\.location).first", "Coordinate?.none"),
    Mutant("latestlocation", C, "readings.sorted { $0.timestamp < $1.timestamp }", "readings.sorted { $0.timestamp > $1.timestamp }"),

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
    Mutant("migrationkeyforrecords", G, "dataKeys.dataKey(sealedReadingsExist: false, for: .background)", "dataKeys.dataKey(sealedReadingsExist: true, for: .background)"),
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

    # Removing every record.
    # Ahead of removeallskipped, whose `old` this one's holds.
    Mutant("removeallmakeskey", S, NO_KEY_GUARD + "\n            try await modelActor.removeAll()",
           "try await handle.modelActor().removeAll()", mode="stmt"),
    Mutant("removeallskipped", S, "try await modelActor.removeAll()", "_ = modelActor", mode="stmt"),
    Mutant("removeallkeepsreadings", V, "try modelContext.delete(model: SealedPressureReading.self)", "", mode="stmt"),
    Mutant("removeallkeepssummaries", V, "try modelContext.delete(model: SealedHourlyPressure.self)", "", mode="stmt"),
    Mutant("removallerrorasfetch", V, "throw .cannotSave", "throw .cannotFetch", mode="stmt"),
    # The ground's height (layout 4).
    Mutant("elevationnotsealed", R, "elevation = reading.elevation?.converted(to: .meters).value", "elevation = nil", mode="stmt"),
    Mutant("elevationinfeetsealed", R, "reading.elevation?.converted(to: .meters).value", "reading.elevation?.converted(to: .feet).value"),
    # `value == nil ? 0 : 1` is the flag of the elevation and of the retrieval time alike.
    Mutant("flagalwaysset", R, "value == nil ? 0 : 1", "1"),
    # The flag the elevation and the retrieval time share is the one `flag <= 1` left in the
    # file; the air's and the conditions' are in SealedPressureReading+Fields.swift.
    Mutant("elevationflagunchecked", R, "flag <= 1", "true", nth=0),
    Mutant("layoutthreereadselevation", R, "elevation = try isCurrent || isWithoutFamily || isWithoutRetrieval ? Self.flaggedValue(bytes[192 ..< 201]) : nil",
           "elevation = try Self.flaggedValue(bytes[192 ..< 201])", mode="stmt"),
    # `isWithoutElevation` is declared first, then read in the layouts known, then for the air.
    Mutant("layoutthreerefused", R, "isWithoutElevation", "false", nth=1),
    Mutant("layoutthreelengthunchecked", R, "bytes.count == Self.byteCountWithoutElevation && bytes.first == Self.layoutWithoutElevation", "bytes.first == Self.layoutWithoutElevation"),
    # The time of retrieval (layout 5).
    Mutant("retrievalnotsealed", R, "retrievedAt = reading.retrievedAt?.timeIntervalSinceReferenceDate", "retrievedAt = nil", mode="stmt"),
    Mutant("retrievalnotopened", R, "plaintext.retrievedAt.map(Date.init(timeIntervalSinceReferenceDate:))", "nil"),
    Mutant("retrievalaselevation", R, "Self.flagged(elevation) + Self.flagged(retrievedAt)", "Self.flagged(retrievedAt) + Self.flagged(elevation)"),
    # The mutant before this one writes `Self.flagged(retrievedAt)` first; the original is the second.
    Mutant("retrievalnotwritten", R, "Self.flagged(retrievedAt)", "Data(count: 9)", nth=1),
    # `isWithoutRetrieval` is declared first, then read in the layouts known, for the air and for
    # the elevation.
    Mutant("layoutfourrefused", R, "isWithoutRetrieval", "false", nth=1),
    Mutant("layoutfourwithoutair", R, "isWithoutRetrieval", "false", nth=2),
    Mutant("layoutfourwithoutelevation", R, "isWithoutRetrieval", "false", nth=3),
    Mutant("layoutfourlengthunchecked", R, "bytes.count == Self.byteCountWithoutRetrieval", "true"),
    Mutant("layoutfourbyteunchecked", R, "bytes.first == Self.layoutWithoutRetrieval", "true"),
    Mutant("layoutfourreadsretrieval", R, "retrievedAt = try isCurrent || isWithoutFamily ? Self.flaggedValue(bytes[201 ..< 210]) : nil",
           "retrievedAt = try Self.flaggedValue(bytes[201 ..< 210])", mode="stmt"),
    Mutant("summarylayoutone", "PressureHistoryRecord.swift", "2", "1"),
    # The reading's layout comes before the summary's in the file, so its 6 is the first, whatever
    # number the mutant before this one wrote after it.
    Mutant("readinglayoutfive", "PressureHistoryRecord.swift", "6", "5", nth=0),
    # The device family (reading layout 6, summary layout 2).
    Mutant("unknownfamilynone", "DeviceFamily+SealedCode.swift", "return nil", "self = .none", mode="stmt"),
    # The mutant before this one writes `self = .none` after case 0's; the original is the first.
    Mutant("zerounknown", "DeviceFamily+SealedCode.swift", "self = .none", "return nil", mode="stmt", nth=0),
    Mutant("oneopensipad", "DeviceFamily+SealedCode.swift", "self = .some(.iPhone)", "self = .some(.iPad)", mode="stmt"),
    # The mutant before this one writes `self = .some(.iPad)` in case 1; case 2's original is the second.
    Mutant("twoopensiphone", "DeviceFamily+SealedCode.swift", "self = .some(.iPad)", "self = .some(.iPhone)", mode="stmt", nth=1),
    Mutant("familynotsealed", R, "deviceFamily = reading.deviceFamily?.code ?? 0", "deviceFamily = 0", mode="stmt"),
    Mutant("familynotopened", R, "deviceFamily = isCurrent ? bytes[210] : 0", "deviceFamily = 0", mode="stmt"),
    Mutant("familynotwritten", R, "Data([deviceFamily])", "Data([0])"),
    Mutant("readingfamilyunknownkept", R, "DeviceFamily?.init(code: plaintext.deviceFamily)", "DeviceFamily??.some(.none)"),
    # `isWithoutFamily` is declared first, then read in the layouts known, for the air, the
    # elevation and the time of retrieval.
    Mutant("layoutfiverefused", R, "isWithoutFamily", "false", nth=1),
    Mutant("layoutfivewithoutretrieval", R, "isWithoutFamily", "false", nth=4),
    Mutant("layoutfivelengthunchecked", R, "bytes.count == Self.byteCountWithoutFamily", "true"),
    Mutant("summaryfamilynotsealed", Q, "deviceFamily = hourly.deviceFamily.code", "deviceFamily = DeviceFamily.iPhone.code", mode="stmt"),
    Mutant("summaryfamilynotopened", Q, "deviceFamily = isCurrent ? bytes[51] : DeviceFamily.iPhone.code", "deviceFamily = DeviceFamily.iPhone.code", mode="stmt"),
    Mutant("summaryfamilyunknownkept", Q, "DeviceFamily?.init(code: plaintext.deviceFamily) ?? nil", "DeviceFamily?.init(code: plaintext.deviceFamily) ?? .iPhone"),
    Mutant("summarylayoutonerefused", Q, "isCurrent || isWithoutFamily", "isCurrent"),
    # The merged series every read returns (PressureHistoryEntry+DeviceFamily.swift).
    Mutant("ipadminutekept", "PressureHistoryEntry+DeviceFamily.swift",
           "!minutes.contains(OncePerMinute.minute(of: entry.timestamp)) && !summedUpHours.contains(hour)", "!summedUpHours.contains(hour)"),
    Mutant("ipadreadingoveriphonesummary", "PressureHistoryEntry+DeviceFamily.swift",
           "!minutes.contains(OncePerMinute.minute(of: entry.timestamp)) && !summedUpHours.contains(hour)",
           "!minutes.contains(OncePerMinute.minute(of: entry.timestamp))", nth=0),
    Mutant("ipadsummarykept", "PressureHistoryEntry+DeviceFamily.swift", "!hours.contains(hour)", "true"),
    Mutant("everybarometertheiphones", "PressureHistoryEntry+DeviceFamily.swift",
           "reading.source == .barometer && reading.deviceFamily == .iPhone", "reading.source == .barometer"),
    Mutant("noipadbarometer", "PressureHistoryEntry+DeviceFamily.swift", "reading.source == .barometer && reading.deviceFamily == .iPad", "false"),
    # `entry.isTheIPadsBarometer` is read by the minute rule, then by the place rule.
    Mutant("ipadsanywhere", "PressureHistoryEntry+DeviceFamily.swift", "entry.isTheIPadsBarometer", "false", nth=1),
    # `entry.isTheIPhonesBarometer` is read by the minute rule, then by the place rule's fixes.
    Mutant("ipadfixescount", "PressureHistoryEntry+DeviceFamily.swift", "entry.isTheIPhonesBarometer", "true", nth=1),
    Mutant("anyplacewilldo", "PressureHistoryEntry+DeviceFamily.swift", "return location.isSamePlace(as: iPhone)", "return true", mode="stmt"),
    # `entry.reading.location` is read for the fixes, then for the iPad's entry. An iPad's entry
    # with no location, or with no iPhone fix within the hour, stays: each mutant below places the
    # missing one nowhere, a point no place is the same as.
    Mutant("unlocatedipaddropped", "PressureHistoryEntry+DeviceFamily.swift", "entry.reading.location",
           "entry.reading.location ?? Coordinate(latitude: .nan, longitude: .nan)", nth=1),
    Mutant("unfixedipaddropped", "PressureHistoryEntry+DeviceFamily.swift", "iPhoneFixes.nearest(to: entry.timestamp)",
           "Optional(iPhoneFixes.nearest(to: entry.timestamp) ?? Coordinate(latitude: .nan, longitude: .nan))"),
    # An iPhone entry whose figures aren't finite displaces nothing, as compaction passes it over.
    Mutant("nonfiniteiphonedisplaces", "PressureHistoryEntry+DeviceFamily.swift",
           "entry.timestamp.timeIntervalSince1970.isFinite && entry.hasFiniteFigures", "entry.timestamp.timeIntervalSince1970.isFinite"),
    Mutant("readingpressureunchecked", "PressureHistoryEntry+DeviceFamily.swift", "[reading.pressure]", "[Measurement<UnitPressure>]()"),
    Mutant("summaryextremesunchecked", "PressureHistoryEntry+DeviceFamily.swift", "[hourly.mean, hourly.minimum, hourly.maximum]", "[hourly.mean]"),
    Mutant("noneighbourbefore", A, "hours.lowerBound == .min ? nil : hours.lowerBound - 1", "nil"),
    Mutant("noneighbourafter", A, "hours.upperBound == .max ? nil : hours.upperBound + 1", "nil"),
    Mutant("neighbourentriesreturned", A, "hours.contains(SealedPressureReading.hour(of: $0.timestamp))", "true"),
    # Compaction keeps a settled reading over an estimate, then the later retrieval. Each mutant
    # after the first writes its `old` into the text again, so the later ones pick the original.
    Mutant("compactionstandingignored", C, "[isTheIPads ? 1 : 0, timestamp, isProvisional ? 1 : 0, retrievedAt.map { -$0 } ?? .infinity]", "[timestamp]"),
    Mutant("compactionestimatefirst", C, "isProvisional ? 1 : 0", "isProvisional ? 0 : 1"),
    Mutant("compactionprovisionalignored", C, "isProvisional ? 1 : 0", "0"),
    Mutant("compactionundatedfirst", C, "retrievedAt.map { -$0 } ?? .infinity", "retrievedAt.map { -$0 } ?? -.infinity"),
    Mutant("compactionearlierretrieval", C, "retrievedAt.map { -$0 }", "retrievedAt.map { $0 }", nth=1),
    Mutant("provisionalnotread", C, "value.isProvisional", "false"),
    # Compaction keeps the iPhone's reading of a minute and its hours over the iPad's.
    Mutant("compactionfamilyignored", C, "isTheIPads ? 1 : 0", "0"),
    Mutant("compactionipadfirst", C, "isTheIPads ? 1 : 0", "isTheIPads ? 0 : 1"),
    Mutant("compactionipadunread", C, "value.deviceFamily == .iPad", "false"),
    Mutant("hourofreadingsipads", C, "allBarometer.contains { $0.value.deviceFamily == .iPhone }", "false"),
    Mutant("hourofsummaryipads", C, "allEarlier.contains { $0.value.deviceFamily == .iPhone }", "false"),
    Mutant("displacedreadingskept", C, "displacedReadings.forEach { modelContext.delete($0.record) }", "", mode="stmt"),
    Mutant("displacedsummarieskept", C, "displacedSummaries.forEach { modelContext.delete($0.record) }", "", mode="stmt"),
    Mutant("displacedsummariesuncounted", "PressureHistoryCompaction.swift", "displacedSummaries + other.displacedSummaries", "displacedSummaries"),
    # Entries without superseded readings (PressureHistoryEntry.swift).
    Mutant("entrysupersedednotremoved", E, "removingTheIPadsWhereTheIPhoneRecorded().removingSupersededReadings(\\.takenReading)", "removingTheIPadsWhereTheIPhoneRecorded()"),
    Mutant("elevationcompactionignored", C, "[elevation == nil ? 1 : 0, elevation ?? 0]", "[]"),
    Mutant("elevationcompactionhighest", C, "elevation ?? 0", "-(elevation ?? 0)"),
    # The forecast refused. appendeager writes the append's work into its new text, so each of
    # these picks the second occurrence, the one that runs without it.
    Mutant("forecastkept", S, "readings.contains(where: { $0.source == .forecast })", "false", nth=1),
    Mutant("forecastrefusedascannotsave", S, "throw PressureHistoryError.forecastNotKept", "throw PressureHistoryError.cannotSave",
           mode="stmt", nth=1),
    # Each record opened with the key it names. `keys[record.keyIdentifier] ?? dataKey` occurs for
    # readings, then summaries, in the actor's reads and again in compaction's.
    Mutant("readingopenedwithcurrent", A, "keys[record.keyIdentifier] ?? dataKey", "dataKey", nth=0),
    Mutant("summaryopenedwithcurrent", A, "keys[record.keyIdentifier] ?? dataKey", "dataKey", nth=1),
    Mutant("compactedreadingopenedwithcurrent", C, "keys[record.keyIdentifier] ?? dataKey", "dataKey", nth=0),
    Mutant("compactedsummaryopenedwithcurrent", C, "keys[record.keyIdentifier] ?? dataKey", "dataKey", nth=1),
    Mutant("otherkeysunasked", A, "dataKeys.dataKey(identifiedBy: identifier)", "dataKey"),
    # The sync's calls on the store.
    Mutant("unsyncedskipped", S, "try await handle.modelActorWithoutMakingAKey()?.unsyncedRecords(limit: limit) ?? []", "[]"),
    # Each ahead of the skipped one whose `old` it holds, as removeallmakeskey is.
    Mutant("marksyncedmakeskey", S, NO_KEY_GUARD + "\n            try await modelActor.markSynced(records)",
           "try await handle.modelActor().markSynced(records)", mode="stmt"),
    Mutant("markallunsyncedmakeskey", S, NO_KEY_GUARD + "\n            try await modelActor.markAllUnsynced()",
           "try await handle.modelActor().markAllUnsynced()", mode="stmt"),
    Mutant("marksyncedskipped", S, "try await modelActor.markSynced(records)", "_ = modelActor", mode="stmt"),
    Mutant("receiveskipped", S, "try await handle.modelActor().receive(records)", "_ = try await handle.modelActor()", mode="stmt"),
    Mutant("markallunsyncedskipped", S, "try await modelActor.markAllUnsynced()", "_ = modelActor", mode="stmt"),
    # Each call but keeping on a history that holds nothing, with no key held: it makes none, and
    # answers as an empty history. Each mutant opens the store as a write does; the skipped mutants
    # before keep each `old` in their else branches.
    Mutant("readingsmakekey", S, "try await handle.modelActorWithoutMakingAKey()?.entries(in: interval).map(\\.reading) ?? []",
           "try await handle.modelActor().entries(in: interval).map(\\.reading)"),
    Mutant("entriesmakekey", S, "try await handle.modelActorWithoutMakingAKey()?.entries(in: interval) ?? []",
           "try await handle.modelActor().entries(in: interval)"),
    Mutant("compactmakeskey", S, "try await handle.modelActorWithoutMakingAKey()?.compact(now: now) ?? .unchanged",
           "try await handle.modelActor().compact(now: now)"),
    Mutant("unsyncedmakekey", S, "try await handle.modelActorWithoutMakingAKey()?.unsyncedRecords(limit: limit) ?? []",
           "try await handle.modelActor().unsyncedRecords(limit: limit)"),
    # What goes out: readings first, up to the limit, then summaries in what is left of it.
    Mutant("zerolimitunbounded", J, "guard limit > 0 else { return [] }", "", mode="stmt"),
    Mutant("readinglimitignored", J, "readings.fetchLimit = limit", "", mode="stmt"),
    Mutant("summarylimitignored", J, "summaries.fetchLimit = limit - unsyncedReadings.count", "", mode="stmt"),
    Mutant("summariesbeyondlimit", J, "unsyncedReadings.count < limit", "true"),
    Mutant("summariesnotsent", J, "unsyncedReadings.count < limit", "false"),
    # `record.syncName = UUID().uuidString` occurs for readings, then summaries.
    Mutant("unnamedreadingsent", J, "record.syncName = UUID().uuidString", "", mode="stmt", nth=0),
    Mutant("unnamedsummarysent", J, "record.syncName = UUID().uuidString", "", mode="stmt", nth=1),
    Mutant("namesunsaved", J, "            try save()", "", mode="stmt", nth=0),
    # What the others hold.
    Mutant("readingsnotmarked", J, "readings.forEach { $0.synced = true }", "", mode="stmt"),
    Mutant("summariesnotmarked", J, "summaries.forEach { $0.synced = true }", "", mode="stmt"),
    # What arrives.
    Mutant("unheldkeykept", J, "records.map(\\.keyIdentifier)", "[Data]()"),
    Mutant("heldreadingnotmarked", J, "heldReadings.filter { !$0.synced }.forEach { $0.synced = true }", "", mode="stmt"),
    Mutant("heldsummarynotmarked", J, "heldSummaries.filter { !$0.synced }.forEach { $0.synced = true }", "", mode="stmt"),
    Mutant("heldreadingkeptagain", J, "!held.contains(record.name)", "true"),
    Mutant("batchduplicatekept", J, "held.insert(record.name)", "", mode="stmt"),
    Mutant("receivedreadingdropped", J, "modelContext.insert(SealedPressureReading(record))", "", mode="stmt"),
    Mutant("receivedsummarydropped", J, "modelContext.insert(SealedHourlyPressure(record))", "", mode="stmt"),
    # `modelContext.rollback()` occurs where a receive fails part way, then where a save fails.
    Mutant("failedreceivenotrolledback", J, "modelContext.rollback()", "", mode="stmt", nth=0),
    Mutant("summaryoverbarometer", J, "try !barometerFamilies(in: record.hour).standsOver(family)", "true"),
    Mutant("heldsummaryignored", J, "summedUpFamilies(of: filed.summaries)[hour, default: []]", "Set<DeviceFamily>()"),
    # A barometer reading of an hour summed up here already.
    Mutant("summedupreadingkept", J, "summedUp[record.hour, default: []].standsOver(family)", "false"),
    Mutant("heldsummariesunseen", J, "Array(Set(records.filter { $0.kind == .reading }.map(\\.hour)))", "[Int]()"),
    Mutant("batchsummaryuncounted", J, "summedUp[record.hour, default: []].insert(family)", "", mode="stmt"),
    Mutant("summedupweatherdropped", J, "return reading.deviceFamily", "return reading.deviceFamily ?? .iPhone", mode="stmt"),
    # Of what meets in an hour, the iPhone's stands over the iPad's, and a family over itself.
    Mutant("iphonestandsovernothing", J, "contains(.iPhone) || contains(family)", "contains(family)"),
    Mutant("familydoesnotstandoveritself", J, "contains(.iPhone) || contains(family)", "contains(.iPhone)", nth=0),
    Mutant("unopenablesummaryiphones", J, "            return .iPad", "            return .iPhone", mode="stmt"),
    Mutant("unopenableheldsummaryipads", J, "opened?.deviceFamily ?? .iPhone", "opened?.deviceFamily ?? .iPad"),
    # `        try save()` occurs in the naming (inside its `if`), markSynced, receive, then markAllUnsynced.
    Mutant("marksyncedunsaved", J, "        try save()", "", mode="stmt", nth=1),
    Mutant("receiveunsaved", J, "        try save()", "", mode="stmt", nth=2),
    Mutant("markallunsaved", J, "        try save()", "", mode="stmt", nth=3),
    Mutant("readingsnotunsynced", J, "readings.forEach { $0.synced = false }", "", mode="stmt"),
    Mutant("summariesnotunsynced", J, "summaries.forEach { $0.synced = false }", "", mode="stmt"),
    Mutant("receivedreadingunsynced", R, "        synced = true", "", mode="stmt"),
    Mutant("receivedsummaryunsynced", Q, "        synced = true", "", mode="stmt"),
    Mutant("readingnamelost", R, "syncName = record.name", "syncName = UUID().uuidString", mode="stmt"),
    Mutant("summarynamelost", Q, "syncName = record.name", "syncName = UUID().uuidString", mode="stmt"),
    Mutant("summarysentasreading", J, "PressureHistoryRecord(name: syncName, kind: .hourly, hour: hour, keyIdentifier: keyIdentifier, sealed: sealed)",
           "PressureHistoryRecord(name: syncName, kind: .reading, hour: hour, keyIdentifier: keyIdentifier, sealed: sealed)"),

    # Starting over: the records under missing keys, found and removed.
    Mutant("missingkeysforgotten", MK, "keyIdentifiers = missing", "keyIdentifiers = []", mode="stmt"),
    Mutant("everykeymissing", MK, "!Self.holds(identifier, in: dataKeys)", "true"),
    Mutant("heldkeymissing", MK, "            return false", "            return true", mode="stmt"),
    Mutant("summarykeysunseen", MK, "Self.firstSummaryKey(besides: seen, in: context)", "nil"),
    Mutant("readingsnotremoved", MK, "try context.delete(model: SealedPressureReading.self, where: #Predicate { $0.keyIdentifier == identifier })", "", mode="stmt"),
    Mutant("summariesnotremoved", MK, "try context.delete(model: SealedHourlyPressure.self, where: #Predicate { $0.keyIdentifier == identifier })", "", mode="stmt"),
    Mutant("sharedkeystillfailed", H, "            state = .unopened", "", mode="stmt"),
    Mutant("forgetswhilemissing", H, "!missing.exist", "true"),
    Mutant("forgetseveryfailure", H, "error.isAboutAMissingKey", "true"),
    Mutant("wrongkeyremembered", H, "self == .missingDataKey || self == .wrongDataKey", "self == .missingDataKey"),
    Mutant("startoverwaitsongate", H, ".personLogged", ".background", nth=1),
    Mutant("startoveropensnothing", H, "        state = .opened(try store.modelActor(sealedUnder: dataKey, dataKeys: dataKeys))", "        _ = try store.modelActor(sealedUnder: dataKey, dataKeys: dataKeys)", mode="stmt"),
    # madekeynotkept, above, leaves this statement unindented in its else branch.
    Mutant("purposeignored", K, "return try dataKeyStore.makeDataKey(for: purpose)", "return try dataKeyStore.makeDataKey(for: .background)", mode="stmt"),
    Mutant("openedholdsnone", H, "return try await modelActor.holdsRecordsUnderMissingKeys(dataKeys: dataKeys)", "return false", mode="stmt"),
    Mutant("openedremovesnothing", H, "try await modelActor.removeRecordsUnderMissingKeys(dataKeys: dataKeys)", "", mode="stmt"),
    Mutant("holdsnone", S, "DeferredTask { try await handle.holdsRecordsUnderMissingKeys() }", "DeferredTask { false }"),
    Mutant("removesnothing", S, "            try await handle.removeRecordsUnderMissingKeys()", "", mode="stmt"),

    # The revision. Each `changes.advance()`, counted in the order the file holds them once
    # appendeager has copied the append's ahead of its original: the append's copy and original (0,
    # 1), the compaction's on a change (2) and on a failure (3), then removeAll (4), receive (5) and
    # removeRecordsUnderMissingKeys (6). Each mutant leaves its original in place, so the later
    # indices stay as they are. The compaction's on a failure isn't planted: a run fails part way
    # only when SQLite fails to save a day, which no test can arrange without a hook for tests.
    Mutant("revisionconstant", S, "changes.current", "0"),
    Mutant("revisionnevercounts", "StoreRevision.swift", "        count.wrappingAdd(1, ordering: .releasing)", "", mode="stmt"),
    Mutant("revisionreadsnothing", "StoreRevision.swift", "count.load(ordering: .acquiring)", "0"),
    Mutant("appendrevisionkept", S, "changes.advance()", "", mode="stmt", nth=1),
    Mutant("compactionrevisionkept", S, "changes.advance()", "", mode="stmt", nth=2),
    Mutant("unchangedcompactioncounts", S, "compaction != .unchanged", "true"),
    Mutant("removeallrevisionkept", S, "changes.advance()", "", mode="stmt", nth=4),
    Mutant("receiverevisionkept", S, "changes.advance()", "", mode="stmt", nth=5),
    Mutant("startoverrevisionkept", S, "changes.advance()", "", mode="stmt", nth=6),
    # appendeager's copy first, then the original, which forecastrefusedascannotsave keeps in its else.
    Mutant("refusedforecastcounts", S, "throw PressureHistoryError.forecastNotKept", "changes.advance()\nthrow PressureHistoryError.forecastNotKept", mode="stmt", nth=1),
]
