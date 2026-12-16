# Planted bugs for PressureHistory; run with `just mutate PressureHistory`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/PressureHistory/<file>
# (or `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression.
# Every mutant must be caught; one that survives needs a test, or a note here saying why it is
# equivalent to the original.
#
# Known equivalent mutants (they survive by design): none planted. The file store's `.cached` scope
# isn't planted: a second store over the same file reads what the first saved, so no test can tell
# one ModelContainer per file from one per resolution; the scope saves a second SQLite connection.
#
# Not planted: the handle's keeping of the model actor it made (PressureHistoryModelActorHandle).
# Without it every call gets a model context of its own over the same ModelContainer, and every
# test still passes: a failed save's unsaved inserts go with its context either way. Nor is the
# thread the model actor is made on, which no test can see without a hook added for tests.
#
# Not planted: the guard that makes a location of both stored degrees or neither; the store writes
# both or neither, so only a record no version wrote could reach it.
#
# Not planted: the logging in each catch, and PressureReading's nil for a source this version
# doesn't know, which only a reading synced in from a later version could reach (the mutant
# `sourcelost` below reaches it through a source this version writes wrongly).
#
# The predicate inside #Predicate can't hold a mutant switch, so the range's ends are mutated where
# they are read from the interval instead.
#
# PressureHistory.pins.json beside this file names the tests that caught each mutant; `just mutate`
# writes it, and it is committed. LIMIT, when set, is how many seconds a bundle may run under a
# mutant before it counts as caught (120 by default).

TESTS = ["PressureHistoryTests"]

S = "PressureHistoryStore.swift"
A = "PressureHistoryModelActor.swift"
M = "StoredPressureReading.swift"

MUTANTS = [
    Mutant("defaultnotcached", S, ".cached", "Scope.unique as Scope", nth=0),
    Mutant("defaultondisk", S,
           'ModelConfiguration("PressureHistory", isStoredInMemoryOnly: true, cloudKitDatabase: .none)',
           'ModelConfiguration("PressureHistory", url: FileManager.default.temporaryDirectory.appending(path: "Mutant.store"), cloudKitDatabase: .none)'),
    Mutant("fileinmemory", S,
           'ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)',
           'ModelConfiguration("PressureHistory", isStoredInMemoryOnly: true, cloudKitDatabase: .none)'),
    Mutant("openfailureasfetch", S, "handle = .failure(.cannotOpenStore)", "handle = .failure(.cannotFetch)", mode="stmt"),
    # An eager append: it starts keeping the readings as soon as the work is made, and again when
    # the work is executed.
    Mutant("appendeager", S,
           "return DeferredTask { try await handle.get().modelActor().append(readings) }",
           "let work = DeferredTask { try await handle.get().modelActor().append(readings) }\nwork.run()\nreturn work",
           mode="stmt"),
    # The mutant before this one writes the append into its new text, so this one's `old` is the
    # second occurrence.
    Mutant("appendskipped", S, "try await handle.get().modelActor().append(readings)", "_ = try handle.get()", mode="stmt", nth=1),
    Mutant("insertdropped", A, "modelContext.insert(StoredPressureReading(reading))", "", mode="stmt"),
    Mutant("savedropped", A, "try modelContext.save()", "", mode="stmt"),
    Mutant("rollbackdropped", A, "modelContext.rollback()", "", mode="stmt"),
    Mutant("saveerrorasfetch", A, "throw .cannotSave", "throw .cannotFetch", mode="stmt"),
    # The mutant before this one writes a `throw .cannotFetch` above the fetch's own.
    Mutant("fetcherrorassave", A, "throw .cannotFetch", "throw .cannotSave", mode="stmt", nth=1),
    # The first of each pair writes `interval.start` (or `.end`) into its new text, so the second's
    # `old` is the second occurrence.
    Mutant("startexclusive", A, "interval.start", "interval.start.addingTimeInterval(0.000_001)"),
    Mutant("startignored", A, "interval.start", "Date.distantPast", nth=1),
    Mutant("endexclusive", A, "interval.end", "interval.end.addingTimeInterval(-0.000_001)"),
    Mutant("endignored", A, "interval.end", "Date.distantFuture", nth=1),
    Mutant("unsorted", A, r"[SortDescriptor(\.timestamp)]", "[]"),
    Mutant("readwrongunit", A, "UnitPressure.kilopascals", "UnitPressure.hectopascals"),
    Mutant("timestamplost", A, "stored.timestamp", "Date(timeIntervalSince1970: 0)"),
    Mutant("storedunconverted", M, "reading.pressure.converted(to: .kilopascals).value", "reading.pressure.value"),
    Mutant("timestampnotstored", M, "timestamp = reading.timestamp", "", mode="stmt"),
    Mutant("sourcelost", M, "reading.source.rawValue", '"unknown"'),
    Mutant("latitudenotstored", M, "latitude = reading.location?.latitude", "latitude = nil", mode="stmt"),
    Mutant("longitudenotstored", M, "longitude = reading.location?.longitude", "longitude = nil", mode="stmt"),
    # The first keeps the whole location in its else branch, so the second finds `stored.latitude`
    # once.
    Mutant("locationnotread", A, "Coordinate(latitude: stored.latitude, longitude: stored.longitude)", "nil"),
    Mutant("latitudereadaslongitude", A, "stored.latitude", "stored.longitude"),
]
