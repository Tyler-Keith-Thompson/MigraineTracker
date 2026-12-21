# Planted bugs for BarometerService; run with `just mutate BarometerService`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/BarometerService/<file>
# (or `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression.
# Every mutant must be caught; one that survives needs a test, or a note here saying why it is
# equivalent to the original.
#
# Known equivalent mutants (they survive by design): none.
#
# Not planted: an element holding no reading dropped (`guard let held else { return nil }`): a
# guard's binding can't sit inside a schema's branch, and `element.0` there is no expression a
# schema can wrap alone. anElementHoldingNoReadingStays pins it.
#
# Not planted: removingSupersededReadings keying a reading whose timestamp isn't a number by its
# source and time instead of `.alone`. Such a key equals no other, itself included, so every lookup
# misses and each such reading stays, as with a key of its own: the mutant is equivalent. The case
# is kept so the rule doesn't hang on how Dictionary treats NaN.
#
# Not planted: PressureReadings.Iterator's `finished` flag. It only matters when another thread
# yields between Continuation.finish's two steps, which no test can order deterministically.
#
# Not planted: the termination handler's `stop.cancel()` left out, the handler only holding `stop`.
# AsyncStream releases the handler as it runs it, and AnyCancellable stops the updates on its
# release too, so the updates stop at the same moment either way.
#
# Not planted: the Core Motion translations in _Altimeter.swift's iOS branch (a sample's pressure
# and its timestamp moved from seconds since boot to a date, and which CMError means notAuthorized).
# Only a device with a barometer reaches them, and no test runs on one. The one iOS mutant below,
# `devicebarometer`, is caught in the simulator, which has no barometer.
#
# Not planted: _DeviceModel's model identifier read against a device's ("iPad" for "iPhone" in the
# prefix, `||` for `&&`, uname's failure answered otherwise). Every machine the tests run on names
# its processor ("arm64") and runs no iPad app on a Mac, so each answers no iPad either way; only an
# iPad would tell them apart. The mutants on _DeviceModel.swift below make it say iPad where the
# tests run, which theProductionDeviceModelIsNoIPadWhereTheTestsRun catches.
#
# BarometerService.pins.json beside this file names the tests that caught each mutant; `just mutate`
# writes it, and it is committed. LIMIT, when set, is how many seconds a bundle may run under a
# mutant before it counts as caught (120 by default).

TESTS = ["BarometerServiceTests"]

S = "BarometerService.swift"
R = "PressureReadings.swift"
A = "_Altimeter.swift"
Z = "_BarometerService+Authorization.swift"
W = "PressureReading+Superseded.swift"
D = "_DeviceModel.swift"

MUTANTS = [
    # Each mutant writes its `old` and `new` into the file, so the ones after it count occurrences
    # in the mutated text: after the first, `true` is the authorized case's second; after the first
    # two, the restricted case's `false` is the third and the denied case's the fourth.
    Mutant("notdeterminedrefused", S, "true", "false", nth=0),
    Mutant("authorizedrefused", S, "true", "false", nth=1),
    Mutant("restrictedallowed", S, "false", "true", nth=2),
    Mutant("deniedallowed", S, "false", "true", nth=3),
    Mutant("cancelledstarts", S, "!Task.isCancelled", "true"),
    # `altimeter.isRelativeAltitudeAvailable` occurs twice: isAvailable's, then the readings' guard.
    Mutant("deviceavailableignored", S, "altimeter.isRelativeAltitudeAvailable", "true", nth=0),
    Mutant("devicenotavailable", S, "altimeter.isRelativeAltitudeAvailable", "false", nth=0),
    Mutant("availabilityignored", S, "altimeter.isRelativeAltitudeAvailable", "true", nth=1),
    # An iPad counts as having no barometer. `!deviceModel.isIPad` occurs twice: isAvailable's, then
    # the readings' guard.
    Mutant("ipadavailable", S, "!deviceModel.isIPad", "true", nth=0),
    Mutant("noneavailable", S, "!deviceModel.isIPad", "false", nth=0),
    Mutant("ipadrecords", S, "!deviceModel.isIPad", "true", nth=1),
    Mutant("macisipad", D, "ProcessInfo.processInfo.isMacCatalystApp", "true"),
    Mutant("everymodelipad", D, "Self.machine.hasPrefix(\"iPad\")", "true"),
    Mutant("machineipad", D, "String(bytes: bytes.prefix { $0 != 0 }, encoding: .utf8) ?? \"\"", "\"iPad13,4\""),
    Mutant("authorizationignored", S, "altimeter.authorizationStatus.allowsUpdates", "true"),
    Mutant("unavailableasnotauthorized", S, "continuation.finish(throwing: .unavailable)", "continuation.finish(throwing: .notAuthorized)", mode="stmt"),
    # The mutant before this one writes a second `finish(throwing: .notAuthorized)`; the authorization guard's comes after it.
    Mutant("notauthorizedasunavailable", S, "continuation.finish(throwing: .notAuthorized)", "continuation.finish(throwing: .unavailable)", mode="stmt", nth=1),
    Mutant("failurefinishesquietly", S, "continuation.finish(throwing: error)", "continuation.finish()", mode="stmt"),
    Mutant("sampledropped", S, "continuation.yield(PressureReading(sample))", "", mode="stmt"),
    # `stop` kept alive for good in the handler's place, so neither the handler nor its release
    # stops the updates (leaving the statement out would release it, and stop them, at once).
    Mutant("terminationkeepsupdates", S, "continuation.onTermination { stop.cancel() }", "_ = Unmanaged.passRetained(stop)", mode="stmt"),
    Mutant("stopnotcalled", S, "AnyCancellable { updates.stop() }", "AnyCancellable { _ = updates }"),
    Mutant("wrongunit", S, "UnitPressure.kilopascals", "UnitPressure.hectopascals"),
    Mutant("timestampdropped", S, "sample.timestamp", "Date(timeIntervalSince1970: 0)"),
    Mutant("pressuredropped", S, "sample.pressure", "0"),
    Mutant("failurenotyielded", R, "base.yield(.failure(error))", "", mode="stmt"),
    Mutant("neverfinished", R, "base.finish()", "", mode="stmt"),
    Mutant("readingnotyielded", R, "base.yield(.success(reading))", "", mode="stmt"),
    Mutant("terminationignored", R, "base.onTermination = { _ in action() }", "", mode="stmt"),
    Mutant("buildskipped", R, "build(Continuation(base: continuation))", "", mode="stmt"),
    Mutant("standinavailable", A, "false", "true"),
    Mutant("standinsilent", A, "handler(.failure(.unavailable))", "", mode="stmt"),
    Mutant("locationdropped", "PressureReading.swift", "self.location = location", "self.location = nil", mode="stmt"),
    Mutant("devicebarometer", A, "CMAltimeter.isRelativeAltitudeAvailable()", "true"),
    # The authorization request, in a file of its own. `altimeter.authorizationStatus` occurs three
    # times there: the status property's, the request's first read and its last.
    Mutant("statusnotread", Z, "altimeter.authorizationStatus", "MotionAuthorizationStatus.authorized", nth=0),
    Mutant("answeredaskedagain", Z, "current == .notDetermined", "true"),
    Mutant("staleanswer", Z, "altimeter.authorizationStatus", "current", nth=2),
    Mutant("refusalthrown", Z, "error == .notAuthorized", "false"),
    Mutant("unavailableswallowed", Z, "error == .notAuthorized", "true"),
    Mutant("barometerneverstarted", Z, "for try await _ in readings {\n                    break\n                }", "", mode="stmt"),
    Mutant("readingsforever", Z, "break", "", mode="stmt"),
    Mutant("silentrefusalundecided", Z, "refused && answer == .notDetermined", "false"),
    # The rule every reader of the weather series shares, in PressureReading+Superseded.swift.
    Mutant("retrievalnotkept", "PressureReading.swift", "self.retrievedAt = retrievedAt", "self.retrievedAt = nil", mode="stmt"),
    # `false` occurs once there: isProvisional's answer for a reading with no time of retrieval.
    Mutant("undatedprovisional", W, "false", "true"),
    Mutant("hourendincluded", W, "retrievedAt < endOfHour", "retrievedAt <= endOfHour"),
    Mutant("hourendlate", W, "(timestamp.timeIntervalSince1970 / 3_600).rounded(.down) + 1", "(timestamp.timeIntervalSince1970 / 3_600).rounded(.down) + 2"),
    # The mutant before this one writes the expression twice; the original is the second.
    Mutant("hourendrounded", W, "(timestamp.timeIntervalSince1970 / 3_600).rounded(.down)", "(timestamp.timeIntervalSince1970 / 3_600).rounded()", nth=1),
    Mutant("othersource", W, "source == other.source", "true"),
    Mutant("othermoment", W, "timestamp == other.timestamp", "true"),
    Mutant("supersedesbackwards", W, "other.standing.precedes(standing)", "standing.precedes(other.standing)"),
    Mutant("settlednotfirst", W, "guard isSettled == other.isSettled else { return !isSettled }", "", mode="stmt"),
    Mutant("provisionalfirst", W, "!isSettled", "isSettled"),
    Mutant("undatedlatest", W, "retrievedAt?.timeIntervalSinceReferenceDate ?? -.infinity", "retrievedAt?.timeIntervalSinceReferenceDate ?? .infinity"),
    Mutant("plainless", W, "retrievedAt.isTotallyOrdered(belowOrEqualTo: other.retrievedAt) && !other.retrievedAt.isTotallyOrdered(belowOrEqualTo: retrievedAt)",
           "retrievedAt < other.retrievedAt"),
    Mutant("ordertiesprecede", W, "!other.retrievedAt.isTotallyOrdered(belowOrEqualTo: retrievedAt)", "true"),
    Mutant("momentwithoutsource", W, "reading.source", "PressureSource.weather"),
    Mutant("firstkept", W, "if let kept = highest[moment], !kept.precedes(held.standing) { continue }", "if highest[moment] != nil { continue }", mode="stmt"),
    Mutant("lastkept", W, "if let kept = highest[moment], !kept.precedes(held.standing) { continue }", "", mode="stmt"),
    Mutant("nonesuperseded", W, "held.standing.precedes(top)", "false"),
]
