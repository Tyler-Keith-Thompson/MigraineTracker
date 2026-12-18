# Planted bugs for MigraineRiskService; run with `just mutate MigraineRiskService`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/MigraineRiskService/<file>
# (or `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression.
# Every mutant must be caught; one that survives needs a test, or a note here saying why it is
# equivalent to the original.
#
# Known equivalent mutants (they survive by design): none.
#
# Not planted: _LocalNotifications, over UNUserNotificationCenter. Asking for permission shows the
# system's sheet and the answer comes from the person, so no test reaches it; the service's tests
# mock the seam above it.
#
# MigraineRiskService.pins.json beside this file names the tests that caught each mutant; `just mutate`
# writes it, and it is committed. LIMIT, when set, is how many seconds a bundle may run under a
# mutant before it counts as caught (120 by default).

TESTS = ["MigraineRiskServiceTests"]

R = "MigraineRiskService.swift"
M = "MigraineModelStore.swift"
K = "MigraineModelDataKeySource.swift"
S = "StoredMigraineModel.swift"

MUTANTS = [
    # Working out the risk. Each mutant keeps its `old` beside its `new`, so a later one on the same
    # text picks the original copy with `nth=`.
    Mutant("noassessatrun", R, "await assess()", "", mode="stmt", nth=0),
    Mutant("noassessafterfill", R, "await assess()", "", mode="stmt", nth=1),
    Mutant("noassessforrisks", R, "_ = await service.assessAndTell()", "", mode="stmt"),
    Mutant("assessmentnottold", R, "assessments.send(assessment)", "", mode="stmt"),
    Mutant("queuebypassed", R, "try await queue.enqueue { await job() }", "await job()"),
    Mutant(
        "staleaccepted", R,
        "now.addingTimeInterval(-Self.freshness) ..< now.addingTimeInterval(1)",
        "now.addingTimeInterval(-Self.featureSpan) ..< now.addingTimeInterval(1)",
    ),
    Mutant(
        "thishourleftout", R,
        "now.addingTimeInterval(-Self.freshness) ..< now.addingTimeInterval(1)",
        "now.addingTimeInterval(-Self.freshness) ..< now",
    ),
    Mutant(
        "firstexample", R,
        "TrainingSet(entries: recent, migraineStarts: [], hours: hours).examples.last?.features",
        "TrainingSet(entries: recent, migraineStarts: [], hours: hours).examples.first?.features",
    ),
    Mutant("countignored", R, "MigraineRisk(probability: probability, migrainesLogged: migraines.count)", "MigraineRisk(probability: probability, migrainesLogged: 0)"),
    Mutant("insufficientasnoweather", R, "return .insufficientData(missing)", "return .noRecentWeather", mode="stmt"),
    Mutant("failureasnoweather", R, "return .unavailable", "return .noRecentWeather", mode="stmt"),
    # The model kept and fitted again.
    Mutant("hourignored", R, "stored.trainedThrough == trainedThrough", "true"),
    Mutant("missingpredictorused", R, "stored.predictor", "Optional(stored.predictor ?? .insufficientData(.migraines(remaining: 5)))"),
    # A catch's pattern can't be put behind a switch, so its body stands in: rethrowing is the catch
    # missing; a catch of every error is pinned by StoredMigraineModelTests but not planted.
    Mutant("countmismatchfails", S, "            predictor = nil", "            throw LogisticRegression.FeatureCountMismatch()", mode="stmt", nth=0),
    Mutant("unknownpredictorfails", S, "            predictor = nil", "            throw LogisticRegression.FeatureCountMismatch()", mode="stmt", nth=1),
    Mutant("countchangeignored", R, "stored.migrainesLogged == migraines.count", "true"),
    Mutant("neverreused", R, "return CurrentModel(predictor: predictor, stored: stored)", "_ = stored", mode="stmt"),
    Mutant("unfittedatfive", R, "migraines.count < MigrainePredictor.migrainesNeeded", "migraines.count <= MigrainePredictor.migrainesNeeded"),
    Mutant(
        "trainedthroughnow", R,
        "Self.wholeHour(before: now).addingTimeInterval(-TimeInterval(TrainingSet.defaultHorizonInHours) * 60 * 60)",
        "Self.wholeHour(before: now)",
    ),
    Mutant("hournotwhole", R, "(date.timeIntervalSince1970 / 3_600).rounded(.down) * 3_600", "date.timeIntervalSince1970"),
    Mutant("nomigrainelabels", R, "migraines.map(\\.start)", "[Date]()"),
    Mutant("alertforgotten", R, "model?.alert ?? HighRiskAlert()", "HighRiskAlert()"),
    # The alert record remembered, and failing closed.
    Mutant("memoryignored", R, "lastAlert.record ?? read.alert", "read.alert"),
    Mutant("failsopen", R, "lastAlert.record ?? read.alert", "lastAlert.record ?? read.alert ?? HighRiskAlert()"),
    Mutant("memorynotset", R, "lastAlert.record = recorded", "", mode="stmt"),
    Mutant("keptwhileunreadableandinsufficient", R, "alert != nil", "true", nth=0),
    Mutant("keptwhileunreadable", R, "alert != nil", "true", nth=1),
    Mutant("lostasunreadable", R, "            return true", "            return false", mode="stmt", nth=1),
    Mutant("transientaslost", R, "            return false", "            return true", mode="stmt", nth=2),
    Mutant("alwayswritten", R, "guard model != stored else { return }", "", mode="stmt"),
    Mutant("neverkeptwhileinsufficient", R, "await keep(model, over: stored)", "", mode="stmt", nth=0),
    Mutant("neverkeptwithoutweather", R, "await keep(model, over: stored)", "", mode="stmt", nth=1),
    # Notifying.
    Mutant("notifyignoresalert", R, "guard alert.isDue(for: risk.level, at: now) else { return false }", "guard risk.level == .high else { return false }", mode="stmt"),
    Mutant("notifyignorespermission", R, "guard try await notifications.permission().execute() == .allowed else { return false }", "", mode="stmt"),
    Mutant("notificationfailurecounted", R, "try await notifications.post(.highRisk).execute()", "try? await notifications.post(.highRisk).execute()", mode="stmt"),
    Mutant("sentnotrecorded", R, "alert.recording(risk.level, at: now, sent: sent)", "alert.recording(risk.level, at: now, sent: false)"),
    Mutant(
        "wrongbody", R,
        "\"The air pressure is changing in a way linked to migraines. The risk is high for the next 24 hours.\"",
        "\"The risk is high.\"",
    ),
    Mutant("permissionpassthroughswapped", R, "        notifications.permission()\n", "        notifications.requestPermission()\n"),
    # The store.
    Mutant("shortaccepted", M, "bytes.count > Self.identifierLength", "bytes.count >= Self.identifierLength"),
    Mutant("keyidentifierunchecked", M, "guard bytes.prefix(Self.identifierLength) == key.identifier else { throw .wrongDataKey }", "", mode="stmt"),
    Mutant("noprotection", M, "[.atomic, .completeFileProtectionUntilFirstUserAuthentication]", "[.atomic]"),
    Mutant("unsealed", M, "key.seal(JSONEncoder().encode(model), authenticating: Self.authenticatedData)", "JSONEncoder().encode(model)"),
    Mutant("readsmissingfile", M, "guard FileManager.default.fileExists(atPath: url.path) else { return nil }", "", mode="stmt"),
    Mutant("keepsnothing", M, "memory = bytes", "memory = nil", mode="stmt"),
    # The data key.
    Mutant("missingkeymade", K, "guard !sealedModelExists else { throw .missingDataKey }", "", mode="stmt"),
    Mutant("alreadyexistsfails", K, "                    return try dataKeyStore.dataKey()\n", "                    throw DataKeyError.alreadyExists\n", mode="stmt"),
    Mutant("unwrapasunavailable", K, ".cannotUnwrapDataKey", ".dataKeyUnavailable"),
    # Only migraines count until each kind has a model of its own.
    Mutant("everykindcounted", R, "$0.kind == .migraine", "true"),
]
