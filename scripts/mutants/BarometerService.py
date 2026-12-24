# Planted bugs for BarometerService; run with `just mutate BarometerService`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/BarometerService/<file>
# (or `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression.
# Every mutant must be caught; one that survives needs a test, or a note here saying why it is
# equivalent to the original.
#
# Known equivalent mutants (they survive by design): none.
#
# Not planted: the same-place rule's `<=` as `<`. The two differ only for two points exactly 2 km
# apart, which no pair of decimal degrees gives in floating point; the tests take 1.999 and 2.001 km.
#
# Not planted: LocationFixes' guard on a moment that isn't a number. Without it the search lands on
# the first fix and the window's comparison with a NaN gap is false, so the answer is nil either
# way; the guard says so outright. Nor the binary search's `<` as `<=`: with a fix at the moment
# itself, it then stands just before the index found rather than at it, and both are candidates.
#
# Not planted: places() taking fixes from every source's located readings rather than the
# barometer's. Another source's readings carry no family, and every barometer reading carries one,
# so their fixes are filed under a family no barometer reading looks up.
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
# `devicebarometer`, is caught in the watch simulator (BarometerServiceTestsWatchSimulator), which
# has no barometer and builds the same `os(iOS) || os(watchOS)` branch.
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
    # Each reading is marked with the device family that took it.
    Mutant("familyalwaysiphone", S, "deviceModel.isIPad ? .iPad : .iPhone", "DeviceFamily.iPhone"),
    Mutant("familyalwaysipad", S, "deviceModel.isIPad ? .iPad : .iPhone", "DeviceFamily.iPad"),
    Mutant("macisipad", D, "ProcessInfo.processInfo.isMacCatalystApp", "true"),
    Mutant("everymodelipad", D, "Self.machine.hasPrefix(\"iPad\")", "true"),
    Mutant("machineipad", D, "String(bytes: bytes.prefix { $0 != 0 }, encoding: .utf8) ?? \"\"", "\"iPad13,4\""),
    Mutant("authorizationignored", S, "altimeter.authorizationStatus.allowsUpdates", "true"),
    Mutant("unavailableasnotauthorized", S, "continuation.finish(throwing: .unavailable)", "continuation.finish(throwing: .notAuthorized)", mode="stmt"),
    # The mutant before this one writes a second `finish(throwing: .notAuthorized)`; the authorization guard's comes after it.
    Mutant("notauthorizedasunavailable", S, "continuation.finish(throwing: .notAuthorized)", "continuation.finish(throwing: .unavailable)", mode="stmt", nth=1),
    Mutant("failurefinishesquietly", S, "continuation.finish(throwing: error)", "continuation.finish()", mode="stmt"),
    Mutant("sampledropped", S, "continuation.yield(PressureReading(sample, takenOn: family))", "", mode="stmt"),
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
    # The moment readings share: the barometer's minute, every other source's exact time.
    Mutant("othermoment", W, "Moment(self, at: 0) == Moment(other, at: 1)", "true"),
    Mutant("barometermomentexact", W, "reading.source == .barometer", "false"),
    # The mutant before this one wraps the comparison; its original is the one occurrence left.
    Mutant("everymomentaminute", W, "reading.source == .barometer", "true", nth=0),
    Mutant("minuterounded", W, "(reading.timestamp.timeIntervalSince1970 / 60).rounded(.down)", "(reading.timestamp.timeIntervalSince1970 / 60).rounded()"),
    Mutant("ipadnotfirst", W, "guard isTheIPads == other.isTheIPads else { return !other.isTheIPads }", "", mode="stmt"),
    Mutant("ipadfirst", W, "!other.isTheIPads", "other.isTheIPads"),
    Mutant("everyreadingtheipads", W, "deviceFamily == .iPad", "true"),
    # A barometer reading made or decoded without a family is the iPhone's; another source's has none.
    Mutant("weatherfamily", "PressureReading.swift", "source == .barometer ? deviceFamily ?? .iPhone : nil", "deviceFamily"),
    Mutant("familyunnormalized", "PressureReading.swift", "deviceFamily ?? .iPhone", "deviceFamily"),
    Mutant("familynotdecoded", "PressureReading.swift", "try container.decodeIfPresent(DeviceFamily.self, forKey: .deviceFamily)", "nil"),
    # The same-place rule (Coordinate+SamePlace.swift) and the nearest fix (LocationFixes.swift).
    Mutant("placewider", "Coordinate+SamePlace.swift", "Measurement(value: 2, unit: UnitLength.kilometers)", "Measurement(value: 3, unit: UnitLength.kilometers)"),
    Mutant("placenarrower", "Coordinate+SamePlace.swift", "Measurement(value: 2, unit: UnitLength.kilometers)", "Measurement(value: 1.5, unit: UnitLength.kilometers)"),
    Mutant("equatorialradius", "Coordinate+SamePlace.swift", "6_371_008.8", "6_378_137.0"),
    Mutant("longitudeunscaled", "Coordinate+SamePlace.swift", "cos(latitude) * cos(otherLatitude)", "1"),
    Mutant("nanplace", "Coordinate+SamePlace.swift", "distance(to: other).converted(to: .meters).value <= Self.samePlaceDistance.converted(to: .meters).value",
           "distance(to: other) <= Self.samePlaceDistance"),
    # A reading whose pressure isn't finite stands alone, as compaction passes it over.
    Mutant("nonfiniteshares", "PressureReading+Superseded.swift", "time.isNaN || !reading.pressure.value.isFinite", "time.isNaN"),
    # An unknown place is the same as any: unknowns apart, then only two unknowns as one.
    Mutant("unknownsapart", "Coordinate+SamePlace.swift", "return true", "return false", mode="stmt"),
    Mutant("knownapartfromunknown", "Coordinate+SamePlace.swift", "return true", "return first == nil && second == nil", mode="stmt"),
    Mutant("fixwindowwider", "LocationFixes.swift", "60 * 60", "60 * 61"),
    Mutant("fixwindowstrict", "LocationFixes.swift", "abs(times[$0] - time) <= Self.window", "abs(times[$0] - time) < Self.window"),
    Mutant("fixtielater", "LocationFixes.swift", "abs(times[$0] - time) < abs(times[$1] - time)", "abs(times[$0] - time) <= abs(times[$1] - time)"),
    Mutant("fixafteronly", "LocationFixes.swift", "[low - 1, low]", "[low]"),
    Mutant("fixbeforeonly", "LocationFixes.swift", "[low - 1, low]", "[low - 1]", nth=0),
    Mutant("fixunsorted", "LocationFixes.swift", "$0.0 < $1.0", "$0.0 > $1.0"),
    Mutant("unlocatedunplaced", "LocationFixes.swift", "            return fixes[reading.deviceFamily]?.nearest(to: reading.timestamp)", "            return nil", mode="stmt"),
    Mutant("otherfamilysfix", "LocationFixes.swift", "fixes[reading.deviceFamily]", "fixes[DeviceFamily.iPhone]"),
    Mutant("ownlocationignored", "LocationFixes.swift", "guard reading.location == nil, reading.source == .barometer else { return reading.location }", "guard reading.source == .barometer else { return reading.location }", mode="stmt"),
    Mutant("supersedesbackwards", W, "other.standing.precedes(standing)", "standing.precedes(other.standing)"),
    Mutant("settlednotfirst", W, "guard isSettled == other.isSettled else { return !isSettled }", "", mode="stmt"),
    Mutant("provisionalfirst", W, "!isSettled", "isSettled"),
    Mutant("undatedlatest", W, "retrievedAt?.timeIntervalSinceReferenceDate ?? -.infinity", "retrievedAt?.timeIntervalSinceReferenceDate ?? .infinity"),
    Mutant("plainless", W, "retrievedAt.isTotallyOrdered(belowOrEqualTo: other.retrievedAt) && !other.retrievedAt.isTotallyOrdered(belowOrEqualTo: retrievedAt)",
           "retrievedAt < other.retrievedAt"),
    Mutant("ordertiesprecede", W, "!other.retrievedAt.isTotallyOrdered(belowOrEqualTo: retrievedAt)", "true"),
    Mutant("momentwithoutsource", W, ".shared(reading.source, time)", ".shared(PressureSource.weather, time)"),
    Mutant("firstkept", W, "if let kept = highest[moment], !kept.precedes(held.standing) { continue }", "if highest[moment] != nil { continue }", mode="stmt"),
    Mutant("lastkept", W, "if let kept = highest[moment], !kept.precedes(held.standing) { continue }", "", mode="stmt"),
    Mutant("nonesuperseded", W, "held.standing.precedes(top)", "false"),
]
