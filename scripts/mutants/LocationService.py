# Planted bugs for LocationService; run with `just mutate LocationService`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/LocationService/<file>
# (or `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression.
# Every mutant must be caught; one that survives needs a test, or a note here saying why it is
# equivalent to the original.
#
# Known equivalent mutants (they survive by design): none planted.
#
# Not planted, in _LocationManager.swift's iOS branch: the call that shows the system's prompt
# (the test host has no usage description, so Core Location never shows it there, and no test can
# answer it), the reduced accuracy asked of Core Location (the simulator reports no location to
# measure), the mapping of authorized-always (the app never asks for it), the end of a request
# (stopping a manager shows nothing a test can read), the end of the authorization stream once
# the person answers (no test can answer), the main-actor hop of the status read (the status is
# the same off it), and the logging. The mutants below that touch the iOS branch are caught in the
# simulator (SIMULATOR_TESTS), where the test host is undecided and a location asked for without
# permission fails as denied.
#
# LocationService.pins.json beside this file names the tests that caught each mutant; `just mutate`
# writes it, and it is committed. LIMIT, when set, is how many seconds a bundle may run under a
# mutant before it counts as caught (120 by default).

TESTS = ["LocationServiceTests"]

S = "LocationService.swift"
M = "_LocationManager.swift"

MUTANTS = [
    # The getter's read is the first `manager.authorizationStatus`; no mutant below writes another.
    Mutant("statusmisreported", S, "manager.authorizationStatus", ".denied", nth=0),
    Mutant("answeredaskedagain", S, "current == .notDetermined", "true"),
    Mutant("undecidednotasked", S, "current == .notDetermined", "false"),
    Mutant("undecidedasanswer", S, "status != .notDetermined", "true"),
    Mutant("endingstatusstale", S, "return await manager.authorizationStatus", "return .notDetermined", mode="stmt"),
    # `try Task.checkCancellation()` in order: before the request for authorization, inside the
    # lookup's loop, then after it.
    Mutant("askedaftercancel", S, "try Task.checkCancellation()", "", mode="stmt", nth=0),
    Mutant("bufferedfailurebeatscancel", S, "try Task.checkCancellation()", "", mode="stmt", nth=1),
    Mutant("lookingcancelledunavailable", S, "try Task.checkCancellation()", "", mode="stmt", nth=2),
    # The permission check in order: the current location's, then the last known location's.
    Mutant("permissionignored", S, "await manager.authorizationStatus == .authorizedWhenInUse", "true", nth=0),
    # The mutant before this one writes a second check, inside the current location's.
    Mutant("lastknownpermissionignored", S, "await manager.authorizationStatus == .authorizedWhenInUse", "true", nth=1),
    Mutant("lastknownnotcoarse", S, "manager.lastLocation?.coarse", "manager.lastLocation"),
    Mutant("notauthorizedasunavailable", S, "throw LocationError.notAuthorized", "throw LocationError.unavailable", mode="stmt"),
    # The mutant before this one writes a `throw LocationError.unavailable` into the guard above the
    # end's own.
    Mutant("unavailableasnotauthorized", S, "throw LocationError.unavailable", "throw LocationError.notAuthorized", mode="stmt", nth=1),
    Mutant("notcoarse", S, "location.get().coarse", "location.get()"),
    Mutant("latitudenotrounded", S, "(latitude * 100).rounded() / 100", "latitude"),
    Mutant("longitudenotrounded", S, "(longitude * 100).rounded() / 100", "longitude"),
    Mutant("tiestoeven", S, "(latitude * 100).rounded()", "(latitude * 100).rounded(.toNearestOrEven)"),
    Mutant("truncated", S, "(longitude * 100).rounded()", "(longitude * 100).rounded(.towardZero)"),
    # `.restricted` in order: the mapping's case and its value, the unknown default, then the
    # stand-in's status, then its request's.
    Mutant("standinallowed", M, ".restricted", ".authorizedWhenInUse", nth=3),
    Mutant("standinrequestallowed", M, "continuation.yield(.restricted)", "continuation.yield(.authorizedWhenInUse)", mode="stmt"),
    Mutant("standinlocationunavailable", M, "continuation.yield(.failure(.notAuthorized))", "continuation.yield(.failure(.unavailable))", mode="stmt"),
    Mutant("undecidedasrestricted", M, "self = .notDetermined", "self = .restricted", mode="stmt"),
    Mutant("authorizationdelegateunset", M, "manager.delegate = self", "", mode="stmt", nth=0),
    Mutant("statusnotyielded", M, "continuation.yield(status)", "", mode="stmt"),
    Mutant("locationdelegateunset", M, "manager.delegate = self", "", mode="stmt", nth=1),
    Mutant("locationnotrequested", M, "manager.requestLocation()", "", mode="stmt"),
    Mutant("failurenotyielded", M, "continuation.yield(.failure(LocationError(error, logger: Self.logger)))", "", mode="stmt"),
    Mutant("deniedasunavailable", M, "self = .notAuthorized", "self = .unavailable", mode="stmt"),
]
