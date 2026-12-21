# Planted bugs for MigraineRiskService; run with `just mutate MigraineRiskService`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/MigraineRiskService/<file>
# (or `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression.
# Every mutant must be caught; one that survives needs a test, or a note here saying why it is
# equivalent to the original.
#
# Known equivalent mutants (they survive by design): none.
#
# Not planted: the match's training examples reused across kinds (HistoryReads.matchExamples) and
# clipped to the logging's start. The examples are built from the training read, which is cached
# already, and MigraineMatch leaves out every window before the logging's start itself, so either
# mutant changes how much work a risk does and nothing a caller can see.
#
# Not planted: _LocalNotifications, over UNUserNotificationCenter. Asking for permission shows the
# system's sheet and the answer comes from the person, so no test reaches it; the service's tests
# mock the seam above it.
#
# Not planted: the kinds worked out, or the file's pairs written, in the dictionary's own order
# rather than sorted. A dictionary's order changes from one process to the next, so such a mutant
# would be caught in some runs and not others.
#
# MigraineRiskService.pins.json beside this file names the tests that caught each mutant; `just mutate`
# writes it, and it is committed. LIMIT, when set, is how many seconds a bundle may run under a
# mutant before it counts as caught (120 by default).

TESTS = ["MigraineRiskServiceTests"]

R = "MigraineRiskService.swift"
RN = "_MigraineRiskService+Notifications.swift"
H = "HistoryReads.swift"
SR = "StoredModelsRead.swift"
L = "LastAlertRecords.swift"
N = "LocalNotification+HighRisk.swift"
F = "LocalNotification+ForecastMatch.swift"
P = "MatchNotificationPreference.swift"
SM = "StoredMigraineModels.swift"
M = "MigraineModelStore.swift"
K = "MigraineModelDataKeySource.swift"
S = "StoredMigraineModel.swift"

MUTANTS = [
    # Working out the risks. Each mutant keeps its `old` beside its `new`, so a later one on the same
    # text picks the original copy with `nth=`.
    Mutant("noassessatrun", R, "await assess()", "", mode="stmt", nth=0),
    Mutant("noassessafterfill", R, "await assess()", "", mode="stmt", nth=1),
    Mutant("noassessforrisks", R, "_ = await service.assessAndTell()", "", mode="stmt"),
    Mutant("assessmentnottold", R, "self.assessments.send(assessments)", "", mode="stmt"),
    Mutant("queuebypassed", R, "try await queue.enqueue { await job() }", "await job()"),
    Mutant(
        "staleaccepted", H,
        "now.addingTimeInterval(-_MigraineRiskService.freshness) ..< now.addingTimeInterval(1)",
        "now.addingTimeInterval(-_MigraineRiskService.featureSpan) ..< now.addingTimeInterval(1)",
    ),
    Mutant(
        "thishourleftout", H,
        "now.addingTimeInterval(-_MigraineRiskService.freshness) ..< now.addingTimeInterval(1)",
        "now.addingTimeInterval(-_MigraineRiskService.freshness) ..< now",
    ),
    Mutant("firstexample", H, "read = .success(examples.last)", "read = .success(examples.first)", mode="stmt"),
    Mutant("countignored", R, "fitted.risk(of: example.features, migrainesLogged: log.entries.count)", "fitted.risk(of: example.features, migrainesLogged: 0)"),
    Mutant("insufficientasnoweather", R, "return KindAssessment(assessment: .insufficientData(missing), kept: current.stored)", "return KindAssessment(assessment: .noRecentWeather, kept: current.stored)", mode="stmt"),
    Mutant("failureasnoweather", R, "return KindAssessment(assessment: .unavailable, kept: kept)", "return KindAssessment(assessment: .noRecentWeather, kept: kept)", mode="stmt"),
    Mutant("logunreadableasnone", R, "            return .unavailable", "            return .assessed([:])", mode="stmt", nth=1),
    # Each kind from its own entries and its own model.
    Mutant("everykindseesall", R, "kinds[kind] ?? []", "entries"),
    Mutant("migrainesmodelforall", R, "read.models[kind]", "read.models[PainKind.migraine.category]"),
    Mutant("oldestspelling", R, "$0.start > $1.start", "$0.start < $1.start"),
    # The model kept and fitted again.
    Mutant("hourignored", R, "stored.trainedThrough == trainedThrough", "true"),
    # A stand-in that is current but for the missing predictor; one asking for migraines already
    # logged would be fitted again anyway (asksForMigraines).
    Mutant("missingpredictorused", R, "stored.predictor", "Optional(stored.predictor ?? .insufficientData(.migraineHours))"),
    # A catch's pattern can't be put behind a switch, so its body stands in: rethrowing is the catch
    # missing; a catch of every error is pinned by StoredMigraineModelTests but not planted.
    Mutant("countmismatchfails", S, "            predictor = nil", "            throw BayesianLogisticRegression.FeatureCountMismatch()", mode="stmt", nth=0),
    Mutant("unknownpredictorfails", S, "            predictor = nil", "            throw BayesianLogisticRegression.FeatureCountMismatch()", mode="stmt", nth=1),
    Mutant("countchangeignored", R, "stored.migrainesLogged == log.entries.count", "true"),
    # A predictor an earlier version kept asking for migraines already logged.
    Mutant("staleaskingreused", R, "!predictor.asksForMigraines(alreadyLogged: log.entries.count)", "true"),
    Mutant("staleaskingfromtwo", "CurrentModel.swift", "count >= Self.migrainesNeeded", "count > Self.migrainesNeeded"),
    Mutant("neverreused", R, "return CurrentModel(predictor: predictor, stored: stored)", "_ = stored", mode="stmt"),
    Mutant("unfittedatfive", R, "log.entries.count < MigrainePredictor.migrainesNeeded", "log.entries.count <= MigrainePredictor.migrainesNeeded"),
    Mutant(
        "trainedthroughnow", "MigraineRiskService+WholeHour.swift",
        "wholeHour(before: now).addingTimeInterval(-TimeInterval(TrainingSet.defaultHorizonInHours) * 60 * 60)",
        "wholeHour(before: now)",
    ),
    Mutant("hournotwhole", "MigraineRiskService+WholeHour.swift", "(date.timeIntervalSince1970 / 3_600).rounded(.down) * 3_600", "date.timeIntervalSince1970"),
    Mutant("nomigrainelabels", R, "log.entries.map(\\.start)", "[Date]()", nth=1),
    Mutant("alertforgotten", R, "alert ?? HighRiskAlert()", "HighRiskAlert()", nth=0),
    # The history read once for every kind.
    Mutant("trainingnotreused", H, "if let trainingEntries { return try trainingEntries.get() }", "", mode="stmt"),
    Mutant("featuresnotreused", H, "if let recent { return try recent.get() }", "", mode="stmt"),
    # The alert record remembered, and failing closed.
    Mutant("memoryignored", R, "lastAlerts[kind] ?? read.alertRecord(of: kind)", "read.alertRecord(of: kind)"),
    Mutant(
        "failsopen", R,
        "lastAlerts[kind] ?? read.alertRecord(of: kind)",
        "Optional(lastAlerts[kind] ?? read.alertRecord(of: kind) ?? HighRiskAlert())",
    ),
    Mutant("unknownkindskipped", R, "return nil", "continue", mode="stmt"),
    Mutant("otherkindsnotifiedwhileunknown", R, "alerts?[kind]", "lastAlerts[kind] ?? read.alertRecord(of: kind)"),
    Mutant("memorynotset", R, "lastAlerts[kind] = recorded", "", mode="stmt"),
    Mutant("memorynotheld", L, "$0[kind] = newValue", "", mode="stmt"),
    Mutant("keptwhileunknown", R, "alerts != nil", "true"),
    Mutant("failuredropstherecord", R, "alert ?? HighRiskAlert()", "HighRiskAlert()", nth=1),
    Mutant(
        "failurenewrecordforkept", R,
        "stored ?? StoredMigraineModel(predictor: nil, trainedThrough: .distantPast, migrainesLogged: log.entries.count, alert: record)",
        "stored?.with(HighRiskAlert()) ?? StoredMigraineModel(predictor: nil, trainedThrough: .distantPast, migrainesLogged: log.entries.count, alert: record)",
    ),
    Mutant("modelsnotgathered", R, "kept[kind] = assessed.kept", "", mode="stmt"),
    Mutant("lostasunreadable", SR, "            return true", "            return false", mode="stmt"),
    Mutant("transientaslost", SR, "            return false", "            return true", mode="stmt", nth=1),
    Mutant("lostrecordunknown", SR, "HighRiskAlert()", "HighRiskAlert?.none", nth=1),
    Mutant("newkindunknown", SR, "models[kind]?.alert ?? HighRiskAlert()", "models[kind]?.alert"),
    Mutant("alwayswritten", RN, "guard models != stored else { return }", "", mode="stmt"),
    Mutant("neverkept", R, "await keep(kept, over: read.models)", "", mode="stmt"),
    # Notifying.
    Mutant("notifyignoresalert", RN, "guard alert.isDue(for: risk.level, at: now) else { return false }", "guard risk.level == .high else { return false }", mode="stmt"),
    Mutant("notifyignorespermission", RN, "guard try await notifications.permission().execute() == .allowed else { return false }", "", mode="stmt"),
    Mutant("notificationfailurecounted", RN, "try await notifications.post(notification).execute()", "try? await notifications.post(notification).execute()", mode="stmt"),
    Mutant("notifiesofmigraine", RN, "post(.highRisk(of: kind))", "post(.highRisk(of: PainKind.migraine.category))"),
    # Before sentnotrecorded, whose old text sits inside this one: its new spells that text another way.
    Mutant(
        "matchnotrecorded", R,
        "recordingMatch(match, of: kind, at: now, in: alert.recording(risk.level, at: now, sent: sent))",
        "alert.recording(risk.level, at: now, sent: sent == true)",
    ),
    Mutant("sentnotrecorded", R, "alert.recording(risk.level, at: now, sent: sent)", "alert.recording(risk.level, at: now, sent: false)"),
    Mutant(
        "wrongbody", N,
        "\"The air pressure is changing in a way linked to \\(kind.kind.plural). The risk is high for the next 24 hours.\"",
        "\"The risk is high.\"",
    ),
    Mutant("wrongtitle", N, "\"High \\(kind.kind.name) risk\"", "\"High risk\""),
    Mutant("oneidentifier", N, "kind.notificationIdentifier", "\"highMigraineRisk\""),
    Mutant("headacheasmigraine", N, "\"highHeadacheRisk\"", "\"highMigraineRisk\""),
    Mutant("otheridentifiercased", N, "name.folded", "name.description"),
    Mutant("otheridentifierlowercased", N, "name.folded", "name.description.lowercased().filter { !$0.isWhitespace }"),
    Mutant("permissionpassthroughswapped", R, "        notifications.permission()\n", "        notifications.requestPermission()\n"),
    # The file of every kind's model.
    Mutant("earliermodeldropped", SM, "models = [PainKind.migraine.category: try StoredMigraineModel(from: decoder)]", "models = [:]", mode="stmt"),
    Mutant("earliermodelfails", SM, "container.contains(.models)", "true"),
    Mutant("pairsnotwritten", SM, "try container.encode(pairs, forKey: .models)", "try container.encode([Pair](), forKey: .models)", mode="stmt"),
    # The store.
    Mutant("shortaccepted", M, "bytes.count > Self.identifierLength", "bytes.count >= Self.identifierLength"),
    Mutant("keyidentifierunchecked", M, "identifier == current.identifier", "true"),
    Mutant("currentkeyasked", M, "identifier == current.identifier", "false"),
    Mutant("noprotection", M, "[.atomic, .completeFileProtectionUntilFirstUserAuthentication]", "[.atomic]"),
    Mutant("unsealed", M, "key.seal(JSONEncoder().encode(StoredMigraineModels(models)), authenticating: Self.authenticatedData)", "JSONEncoder().encode(StoredMigraineModels(models))"),
    Mutant("readsmissingfile", M, "guard FileManager.default.fileExists(atPath: url.path) else { return nil }", "", mode="stmt"),
    Mutant("keepsnothing", M, "memory = bytes", "memory = nil", mode="stmt"),
    # The data key.
    Mutant("missingkeymade", K, "guard !sealedModelExists else { throw .missingDataKey }", "", mode="stmt"),
    # The fitted model is kept by the app on its own: it waits on a held creation gate.
    Mutant("modelpassesgate", K, ".background", "DataKeyCreationGate.Purpose.personLogged"),
    Mutant("alreadyexistsfails", K, "                    return try dataKeyStore.dataKey()\n", "                    throw DataKeyError.alreadyExists\n", mode="stmt"),
    Mutant("unwrapasunavailable", K, ".cannotUnwrapDataKey", ".dataKeyUnavailable"),
    # The calendar and the person's region (HistoryReads.swift, MigraineRiskService.swift; the
    # region's holidays are TrainingSetModule's PublicHolidays.known(in:), planted there).
    Mutant("trainingdaysnotnextday", H, "hours.upperBound.addingTimeInterval(24 * 60 * 60)", "hours.upperBound"),
    Mutant("recentloaddropped", H, "calendarService.load(in: Self.daysOf(hours), calendar: calendar).execute()", "Optional<CalendarLoad>.none", nth=1),
    Mutant("holidaysdropped", H, "PublicHolidays.known(in: calendar.locale ?? .autoupdatingCurrent)", "nil"),
    Mutant(
        "trainingcalendargmt",
        H,
        "TrainingSet(\n            entries: try await training(hours: hours),\n            migraineStarts: migraineStarts,\n            hours: hours,\n            calendar: calendar,\n            holidays: holidays,\n            calendarLoad: try await trainingCalendarLoad(hours: hours),\n            health: try await trainingHealthSamples(hours: hours) ?? HealthSamples()\n        )",
        "TrainingSet(\n            entries: try await training(hours: hours),\n            migraineStarts: migraineStarts,\n            hours: hours,\n            calendar: TrainingSet.gregorianInGMT,\n            holidays: holidays,\n            calendarLoad: try await trainingCalendarLoad(hours: hours),\n            health: try await trainingHealthSamples(hours: hours) ?? HealthSamples()\n        )",
    ),
    # In the training set's original branch, after the one above wraps it.
    Mutant("trainingloaddropped", H, "trainingCalendarLoad(hours: hours)", "Optional<CalendarLoad>.none", nth=1),
    Mutant("featurespanoneday", R, "73 * 60 * 60", "25 * 60 * 60"),
    # Health, read once for the models and once for the risks, over the look back (HistoryReads.swift).
    Mutant("traininghealthnotreused", H, "if let trainingHealth { return try trainingHealth.get() }", "", mode="stmt"),
    # The original, after trainingcalendargmt copies it first.
    Mutant("traininghealthdropped", H, "trainingHealthSamples(hours: hours) ?? HealthSamples()", "HealthSamples()", nth=1),
    Mutant("recenthealthdropped", H, "Self.healthSamples(of: hours, from: healthService) ?? HealthSamples()", "HealthSamples()"),
    # A failed read left out of the risk, and the model fitted without it not kept; a cancelled one
    # stops the risk. The record a model left unkept carries is not planted: the risk replaces it
    # with the one it records (current.stored.with(recorded)) before anything is kept.
    Mutant("healthfailurefails", H, "            return nil", "            throw HealthServiceError.cannotRead", mode="stmt"),
    Mutant("healthcancellationleftout", H, "            throw CancellationError()", "            return nil", mode="stmt", nth=0),
    Mutant("fittedwithouthealthkept", R, "!reads.fittedWithoutHealth", "true"),
    Mutant("healthnolookback", H, "hours.lowerBound.addingTimeInterval(-TrainingSet.healthLookBack)", "hours.lowerBound"),
    # The forecast read into the hour now, and left out when it can't be read.
    Mutant("forecastleftout", H, "Self.forecast(at: now, locationService: locationService, forecastService: forecastService, clock: clock)", "[PressureReading]()"),
    Mutant(
        "forecastfromlater", H,
        "forecastService.hourlyForecast(at: BarometerService::Coordinate(place), from: now)",
        "forecastService.hourlyForecast(at: BarometerService::Coordinate(place), from: now.addingTimeInterval(3_600))",
    ),
    Mutant(
        "forecastfailurefails", H,
        "            logger.notice(\"Reading the forecast for the risk failed, so it is left out: \\(String(describing: error), privacy: .public)\")\n            return []",
        "            throw error",
        mode="stmt",
    ),
    Mutant("forecastnotimeout", H, "Duration.seconds(10)", "Duration.seconds(3_600)"),
    Mutant("forecastcancellationleftout", H, "                throw CancellationError()", "                return []", mode="stmt"),
    Mutant(
        "noplacestillasks", H,
        "                logger.notice(\"No place is known for the forecast, so the risk is worked out without it\")\n                return []",
        "                return try await forecastService.hourlyForecast(at: BarometerService::Coordinate(latitude: 0, longitude: 0), from: now).execute().readings",
        mode="stmt",
    ),
    # The match: worked out against the kind's own episodes and given to the risk.
    Mutant("matchnoepisodes", R, "log.entries.map(\\.start)", "[Date]()", nth=0),
    Mutant("matchwithoutnow", H, "recentExample()", "Optional<TrainingExample>.none", nth=1),
    # The match's notification: only while the person wants it, once when it turns to a match, once a day.
    Mutant(
        "matchalertwithoutpreference", RN,
        "        guard matchNotification.isOn else { return alert.recordingMatch(false, at: now, sent: false) }",
        "",
        mode="stmt",
    ),
    Mutant("matchoffkeepsrecord", RN, "alert.recordingMatch(false, at: now, sent: false)", "alert"),
    Mutant("matchalertnotdue", RN, "alert.isMatchDue(matched, at: now)", "matched"),
    Mutant("matchsentnotrecorded", RN, "alert.recordingMatch(matched, at: now, sent: sent)", "alert.recordingMatch(matched, at: now, sent: false)"),
    Mutant("matchsamekindasrisk", F, "\"forecastMatch:\" + kind.notificationIdentifier", "kind.notificationIdentifier"),
    Mutant("matchtitlewrong", F, "\"The forecast looks like your \\(kind.kind.name) days\"", "\"The forecast looks like your days\""),
    Mutant("matchbodywrong", F, "\"The weather around now looks like the days of your \\(kind.kind.plural). Open Headfront to see how.\"", "\"Open Headfront.\""),
    # The preference.
    Mutant(
        "turnonkeptafter", P,
        "        defaults.set(true, forKey: Self.key)\n        let notifications = notifications\n        return DeferredTask { try await notifications.requestPermission().execute() }",
        "        let preference = self\n"
        "        return DeferredTask {\n            preference.defaults.set(true, forKey: Self.key)\n"
        "            return try await preference.notifications.requestPermission().execute()\n        }",
        mode="stmt",
    ),
    Mutant("turnoffnotkept", P, "        defaults.set(false, forKey: Self.key)", "", mode="stmt"),
    Mutant("preferenceonbydefault", P, "defaults.bool(forKey: Self.key)", "defaults.object(forKey: Self.key) as? Bool ?? true"),
]
