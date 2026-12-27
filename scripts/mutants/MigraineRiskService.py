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
# Not planted: the kinds worked out, or the file's pairs written, in the dictionary's own order
# rather than sorted. A dictionary's order changes from one process to the next, so such a mutant
# would be caught in some runs and not others.
#
# Not planted: a quiet peak kept for a risk too early to tell (prompting's certainty check). It
# repeats HighRiskAlert's own rule, which MigrainePrediction's mutants pin, and the service's tests
# keep models sure enough that no risk here is too early to tell. Nor the forecast's cap removed from
# the read (HistoryReads.forecast): no risk, match or hunch reads a forecast hour past a day today, so
# it changes nothing a caller can see; withinHorizon's own mutants pin the cap.
#
# MigraineRiskService.pins.json beside this file names the tests that caught each mutant; `just mutate`
# writes it, and it is committed. LIMIT, when set, is how many seconds a bundle may run under a
# mutant before it counts as caught (120 by default).

TESTS = ["MigraineRiskServiceTests"]
# The bundle fits models over thirty migraines in several suites, about a minute alone on a fast Mac and
# more beside other mutants' runs, so 120 s would count a mutant caught by the clock alone.
LIMIT = 600

R = "MigraineRiskService.swift"
RN = "_MigraineRiskService+Notifications.swift"
RD = "_MigraineRiskService+Reads.swift"
FO = "_MigraineRiskService+Following.swift"
H = "HistoryReads.swift"
HF = "HistoryReads+Forecast.swift"
HH = "HistoryReads+Health.swift"
SR = "StoredModelsRead.swift"
L = "LastAlertRecords.swift"
N = "LocalNotification+RiskQuestion.swift"
PR = "_MigraineRiskService+Prompts.swift"
AH = "RiskQuestionAnswerHandler.swift"
QP = "QuietHoursPreference.swift"
F = "LocalNotification+ForecastMatch.swift"
P = "MatchNotificationPreference.swift"
SM = "StoredMigraineModels.swift"
M = "MigraineModelStore.swift"
K = "MigraineModelDataKeySource.swift"
HN = "_MigraineRiskService+Hunches.swift"
HW = "LocalNotification+HunchHolds.swift"
HP = "HunchNotificationPreference.swift"
S = "StoredMigraineModel.swift"
KL = "KindLog.swift"
NA = "NegativeAnswersRead.swift"

TRAINING_SET = """        return try TrainingSet(
            entries: entries,
            migraineStarts: log.ownAttackStarts,
            hours: hours,
            calendar: calendar,
            holidays: holidays,
            calendarLoad: calendarLoad,
            health: health,
            movement: movement,
            log: log
        )"""

MUTANTS = [
    # Working out the risks. Each mutant keeps its `old` beside its `new`, so a later one on the same
    # text picks the original copy with `nth=`.
    Mutant("noassessatrun", FO, "await assess()", "", mode="stmt", nth=0),
    Mutant("noassessafterfill", FO, "await assess()", "", mode="stmt", nth=1),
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
    Mutant("countignored", R, "fitted.risk(of: features, migrainesLogged: log.entries.count)", "fitted.risk(of: features, migrainesLogged: 0)"),
    Mutant("insufficientasnoweather", R, "return KindAssessment(assessment: .insufficientData(missing), kept: current.stored)", "return KindAssessment(assessment: .noRecentWeather, kept: current.stored)", mode="stmt"),
    Mutant("failureasnoweather", R, "return KindAssessment(assessment: .unavailable, kept: kept)", "return KindAssessment(assessment: .noRecentWeather, kept: kept)", mode="stmt"),
    # The second of the log read's three failures, after the cancellation.
    Mutant("logunreadableasnone", R, "            return AssessmentOutcome(assessments: .unavailable, isSettled: false)",
           "            return AssessmentOutcome(assessments: .assessed([:]), isSettled: false)", mode="stmt", nth=1),
    # Each kind from its own entries and its own model.
    Mutant("everykindseesall", KL, "log.filter { $0.kind.category == kind }", "log"),
    Mutant("migrainesmodelforall", R, "read.models[kind]", "read.models[PainKind.migraine.category]"),
    Mutant("oldestspelling", R, "$0.start > $1.start", "$0.start < $1.start"),
    # The model kept and fitted again.
    Mutant("hourignored", RD, "stored.trainedThrough == trainedThrough", "true"),
    # A stand-in that is current but for the missing predictor; one asking for migraines already
    # logged would be fitted again anyway (asksForMigraines).
    Mutant("missingpredictorused", RD, "stored.predictor", "Optional(stored.predictor ?? .insufficientData(.migraineHours))"),
    # A catch's pattern can't be put behind a switch, so its body stands in: rethrowing is the catch
    # missing; a catch of every error is pinned by StoredMigraineModelTests but not planted.
    Mutant("countmismatchfails", S, "            predictor = nil", "            throw BayesianLogisticRegression.FeatureCountMismatch()", mode="stmt", nth=0),
    Mutant("unknownpredictorfails", S, "            predictor = nil", "            throw BayesianLogisticRegression.FeatureCountMismatch()", mode="stmt", nth=1),
    Mutant("countchangeignored", RD, "stored.migrainesLogged == log.entries.count", "true"),
    # A predictor an earlier version kept asking for migraines already logged.
    Mutant("staleaskingreused", RD, "!predictor.asksForMigraines(alreadyLogged: log.entries.count)", "true"),
    Mutant("staleaskingfromtwo", "CurrentModel.swift", "count >= Self.migrainesNeeded", "count > Self.migrainesNeeded"),
    Mutant("neverreused", RD, "return CurrentModel(predictor: predictor, stored: stored)", "_ = stored", mode="stmt"),
    Mutant("unfittedatfive", RD, "log.entries.count < MigrainePredictor.migrainesNeeded", "log.entries.count <= MigrainePredictor.migrainesNeeded"),
    Mutant(
        "trainedthroughnow", "MigraineRiskService+WholeHour.swift",
        "wholeHour(before: now).addingTimeInterval(-TimeInterval(TrainingSet.defaultHorizonInHours) * 60 * 60)",
        "wholeHour(before: now)",
    ),
    Mutant("hournotwhole", "MigraineRiskService+WholeHour.swift", "(date.timeIntervalSince1970 / 3_600).rounded(.down) * 3_600", "date.timeIntervalSince1970"),
    Mutant("alertforgotten", R, "alert ?? HighRiskAlert()", "HighRiskAlert()", nth=0),
    # The history read once for every kind.
    Mutant("trainingnotreused", H, "if let trainingEntries { return try trainingEntries.get() }", "", mode="stmt"),
    Mutant("featuresnotreused", H, "if let recent { return try recent.get() }", "", mode="stmt"),
    # The alert record remembered, and failing closed.
    Mutant("memoryignored", RN, "lastAlerts[kind] ?? read.alertRecord(of: kind)", "read.alertRecord(of: kind)"),
    Mutant(
        "failsopen", RN,
        "lastAlerts[kind] ?? read.alertRecord(of: kind)",
        "Optional(lastAlerts[kind] ?? read.alertRecord(of: kind) ?? HighRiskAlert())",
    ),
    Mutant("unknownkindskipped", RN, "return nil", "continue", mode="stmt"),
    # Survives since MT-99: a question now needs a certainty of early sign or better, and with the
    # record unreadable every kind's model is fitted again from the test's few weeks, which reads as
    # too early to tell, so nothing is due with or without the record. Catching it needs a fitted
    # model that is sure, from a history far longer than a suite's minute allows.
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
    Mutant("alwayswritten", RN, "guard models != stored else { return true }", "", mode="stmt"),
    Mutant("neverkept", R, "keptAll = await keep(kept, over: read.models)", "", mode="stmt"),
    # Notifying: asking, or warning once earned, outside the quiet hours.
    Mutant(
        "promptignoresalert", PR,
        "alert.isDue(for: risk.level, certainty: risk.certainty, at: now, lastEntryStart: lastEntryStart)",
        "risk.level == .high",
    ),
    Mutant("notifyignorespermission", RN, "guard try await notifications.permission().execute() == .allowed else { return false }", "", mode="stmt"),
    Mutant("notificationfailurecounted", RN, "try await notifications.post(notification).execute()", "try? await notifications.post(notification).execute()", mode="stmt"),
    Mutant("asksofmigraine", PR, "RiskQuestion(kind: kind, moment: .now(askedAt: now))", "RiskQuestion(kind: PainKind.migraine.category, moment: .now(askedAt: now))"),
    Mutant("sentnotrecorded", PR, "alert.recording(risk.level, at: now, sent: sent)", "alert.recording(risk.level, at: now, sent: false)"),
    Mutant("matchnotrecorded", R, "recordingMatch(match, of: kind, at: now, in: prompted)", "prompted"),
    Mutant("promptignoresquiet", PR, "quietHours.contains(now, in: calendar)", "false", nth=0),
    Mutant("nopeakkept", PR, "alert = alert.recordingQuietPeak(peak)", "", mode="stmt"),
    Mutant(
        "peakhourasnow", PR,
        "QuietPeak(workedOutAt: now, probability: risk.probability, quietSince: quietSince, calendar: calendar)",
        "QuietPeak(hour: now, probability: risk.probability, quietSince: quietSince)",
    ),
    Mutant(
        "predictionduringepisode", PR,
        "alert.recordingPrediction(at: Self.wholeHour(before: now), madeAt: now, lastEntryStart: lastEntryStart)",
        "alert.recordingPrediction(at: Self.wholeHour(before: now), madeAt: now, lastEntryStart: nil)",
    ),
    Mutant("morningneverasked", PR, "alert.quietPeak != nil", "false"),
    Mutant("morningasnow", PR, ".overnight(hour: hour)", "RiskQuestion.Moment.now(askedAt: hour)"),
    Mutant("morningnotrecorded", PR, "alert = alert.recordingMorningQuestion(at: now, sent: sent)", "", mode="stmt"),
    Mutant("warnswithoutforecast", PR, "precision.stage == .warning && forecastRead", "precision.stage == .warning"),
    Mutant("neverwarns", PR, "precision.stage == .warning && forecastRead", "false"),
    Mutant("warnsofmigraine", PR, "post(.riskWarning(of: kind))", "post(.riskWarning(of: PainKind.migraine.category))"),
    Mutant("predictionwithoutforecast", PR, "risk.level == .high && forecastRead", "risk.level == .high"),
    Mutant("predictionnotmade", PR, "risk.level == .high && forecastRead", "false"),
    Mutant("predictsaheadwithoutplace", H, "forecast.contains { $0.timestamp >= hourOfNow }", "true"),
    Mutant("predictsaheadbehindnow", H, "forecast.contains { $0.timestamp >= hourOfNow }", "!forecast.isEmpty"),
    Mutant("matchinquiet", RN, "guard !isQuiet(at: now) else { return alert }", "", mode="stmt"),
    Mutant("hunchesinquiet", HN, "!isQuiet(at: now)", "true"),
    Mutant("quietnotininputs", RD, "isQuiet(at: now)", "false"),
    # The forecast read a day ahead at most.
    Mutant("horizonlonger", HF, "$0.timestamp <= now.addingTimeInterval(forecastHorizon)", "$0.timestamp <= now.addingTimeInterval(forecastHorizon + 3_600)"),
    Mutant("horizonexclusive", HF, "$0.timestamp <= now.addingTimeInterval(forecastHorizon)", "$0.timestamp < now.addingTimeInterval(forecastHorizon)"),
    # The notifications' words.
    Mutant("questionsaysrisk", N, "\"Are you having a migraine?\"", "\"Is your migraine risk high?\"", nth=2),
    Mutant("othersaskedasmigraine", N, "\"Is your \\(name) flaring?\"", "\"Are you having a migraine?\""),
    Mutant("nocategory", N, "RiskQuestionCategory.identifier", "nil"),
    Mutant("hourcycleignored", N, "cycle == .oneToTwelve || cycle == .zeroToEleven", "true"),
    Mutant("noonasmorning", N, "hour < 12", "hour <= 12"),
    Mutant("midnightaszero", N, "hour % 12 == 0 ? 12 : hour % 12", "hour % 12"),
    Mutant("minutesdroppedtwelve", N, "(minute == 0 ? \"\" : minutes)", "\"\""),
    Mutant("minutesalwaystwelve", N, "(minute == 0 ? \"\" : minutes)", "minutes"),
    Mutant("minutesdroppedtwentyfour", N, "\"\\(hour)\" + minutes", "\"\\(hour)\" + \":00\""),
    Mutant("minutesunpadded", N, "minute < 10 ? \":0\" : \":\"", "\":\""),
    Mutant(
        "wrongbody", N,
        "\"Your \\(kind.kind.name) risk is high for the next 24 hours.\"",
        "\"The risk is high.\"",
    ),
    Mutant("wrongtitle", N, "\"High \\(kind.kind.name) risk\"", "\"High risk\""),
    Mutant("oneidentifier", N, "kind.notificationIdentifier", "\"highMigraineRisk\"", nth=1),
    Mutant("permissionpassthroughswapped", RN, "        notifications.permission()\n", "        notifications.requestPermission()\n"),
    # The file of every kind's model.
    Mutant("earliermodeldropped", SM, "models = [PainKind.migraine.category: try StoredMigraineModel(from: decoder)]", "models = [:]", mode="stmt"),
    Mutant("earliermodelfails", SM, "container.contains(.models)", "true"),
    Mutant("pairsnotwritten", SM, "try container.encode(pairs, forKey: .models)", "try container.encode([Pair](), forKey: .models)", mode="stmt"),
    # The store.
    Mutant("shortaccepted", M, "bytes.count > Self.identifierLength", "bytes.count >= Self.identifierLength"),
    Mutant("keyidentifierunchecked", M, "identifier == current.identifier", "true"),
    Mutant("currentkeyasked", M, "identifier == current.identifier", "false"),
    Mutant("noprotection", M, "[.atomic, .completeFileProtectionUntilFirstUserAuthentication]", "[.atomic]"),
    Mutant("unsealed", M, "key.seal(JSONEncoder().encode(stored), authenticating: Self.authenticatedData)", "JSONEncoder().encode(stored)"),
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
    Mutant("trainingcalendargmt", H, TRAINING_SET, TRAINING_SET.replace("calendar: calendar,", "calendar: TrainingSet.gregorianInGMT,"), mode="stmt"),
    # The copy in trainingcalendargmt's else branch.
    Mutant("nomigrainelabels", H, "log.ownAttackStarts", "[Date]()", nth=1),
    Mutant("trainingloaddropped", H, "trainingCalendarLoad(hours: hours)", "Optional<CalendarLoad>.none"),
    Mutant("featurespanoneday", R, "73 * 60 * 60", "25 * 60 * 60"),
    # Health, read once for the models and once for the risks, over the look back (HistoryReads.swift).
    Mutant("traininghealthnotreused", H, "if let trainingHealth { return try trainingHealth.get() }", "", mode="stmt"),
    Mutant("traininghealthdropped", H, "trainingHealthSamples(hours: hours) ?? HealthSamples()", "HealthSamples()"),
    Mutant("recenthealthdropped", H, "health ?? HealthSamples()", "HealthSamples()"),
    # A failed read left out of the risk, and the model fitted without it not kept; a cancelled one
    # stops the risk. The record a model left unkept carries is not planted: the risk replaces it
    # with the one it records (current.stored.with(recorded)) before anything is kept.
    Mutant("healthfailurefails", HH, "            return nil", "            throw HealthServiceError.cannotRead", mode="stmt", nth=0),
    Mutant("healthcancellationleftout", HH, "            throw CancellationError()", "            return nil", mode="stmt", nth=0),
    Mutant("fittedwithouthealthkept", RD, "!reads.fittedWithoutHealth", "true"),
    Mutant("healthnolookback", HH, "hours.lowerBound.addingTimeInterval(-TrainingSet.healthLookBack)", "hours.lowerBound"),
    # The forecast read into the hour now, and left out when it can't be read.
    Mutant(
        "forecastleftout", H,
        "forecast(from: start)",
        "Optional([PressureReading]())",
    ),
    Mutant(
        "forecastfromlater", HF,
        "forecastService.hourlyForecast(at: BarometerService::Coordinate(place), from: start)",
        "forecastService.hourlyForecast(at: BarometerService::Coordinate(place), from: start.addingTimeInterval(3_600))",
    ),
    # Read on from the newest weather reading, so the hours between it and now have the forecast's.
    Mutant("forecastfromnow", HF, "newest ?? now", "now"),
    Mutant("forecastfrombarometer", HF, "reading.source == .weather", "true"),
    Mutant(
        "forecastfailurefails", HF,
        "            Self.forecastLogger.notice(\"Reading the forecast for the risk failed, so it is left out: \\(String(describing: error), privacy: .public)\")\n            return nil",
        "            throw error",
        mode="stmt",
    ),
    Mutant("forecastnotimeout", HF, "Duration.seconds(10)", "Duration.seconds(3_600)"),
    Mutant("forecastcancellationleftout", HF, "                throw CancellationError()", "                return []", mode="stmt"),
    Mutant(
        "noplacestillasks", HF,
        "                Self.forecastLogger.notice(\"No place is known for the forecast, so the risk is worked out without it\")\n                return []",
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

    # The risks given again while nothing they were worked out from changed (RiskInputs), and only
    # those worked out in full.
    Mutant("lastnevergiven", R, "lastAssessment.assessments(from: inputs)", "Optional<RiskAssessments<PainKind.Category>>.none"),
    Mutant("unsettledgiven", R, "outcome.isSettled", "true"),
    Mutant("lognotcompared", RD, "migraineLog.revision", "0"),
    Mutant("historynotcompared", RD, "history.revision", "0"),
    Mutant("hournotcompared", RD, "Self.wholeHour(before: now)", "Date.distantPast"),
    Mutant("calendarnotcompared", RD, "calendarService.access", "CalendarAccess.allowed"),
    Mutant("healthnotcompared", RD, "try? await healthService.featureAccess().execute()", "HealthFeatureAccess?.none"),
    Mutant("medicationsnotcompared", RD, "try? await healthService.medicationAccess().execute()", "MedicationAccess?.none"),
    Mutant("matchesnotcompared", RD, "matchNotification.isOn", "false"),
    Mutant("unsettledbyhealth", R, "!reads.fittedWithoutHealth", "true"),
    Mutant("unsettledbyunavailable", R, "!assessments.values.contains(.unavailable)", "true"),
    # Declared, set, then read: the third is the settling's.
    Mutant("unsettledbyunkept", R, "keptAll", "true", nth=2),
    # The keep's catch, after the notification's own guard.
    Mutant("failedkeepsettles", RN, "            return false", "            return true", mode="stmt", nth=1),
    Mutant("lastcomparesnothing", "LastAssessment.swift", "$0.inputs == inputs", "true"),
    # The last risk of each kind, kept apart from those: whichever was worked out, and past a failure.
    Mutant("lastriskneverkept", R, "lastRisks.record(outcome.assessments, at: now)", "", mode="stmt"),
    Mutant("failureforgetslastrisk", "LastRisks.swift", "earlier[assessed.key]", "Optional<WorkedOutRisk>.none"),
    Mutant("unsettledbyrecentreads", R, "!reads.recentLeftOutAFailedRead", "true"),
    Mutant("recenthealthfailuresettles", H, "recentWithoutHealth = leavesOut(health)", "recentWithoutHealth = false"),
    Mutant("traininghealthfailuresettles", H, "trainingWithoutHealth = leavesOut(health)", "trainingWithoutHealth = false"),
    # A Health read that failed whole, or left something out: settled at once, never, or by any
    # gap rather than the same one; the doses' gap not counted.
    # The statement inside the guard's else, as a guard let's binding can't sit in an else branch.
    Mutant("failedhealthreadsettles", HH, "return true", "return false", mode="stmt"),
    Mutant("gapsettlesatonce", HH, "        return !lastHealthReadGaps.repeats(gaps)", "        return false", mode="stmt"),
    Mutant("gapneversettles", HH, "        return !lastHealthReadGaps.repeats(gaps)", "        return true", mode="stmt"),
    Mutant("anygapsettles", "LastHealthReadGaps.swift", "return last == gaps", "return last != nil", mode="stmt"),
    Mutant("dosesgapignored", "LastHealthReadGaps.swift", "!samples.unreadKinds.isEmpty || samples.medicationDosesUnread", "!samples.unreadKinds.isEmpty"),
    Mutant("forecastfailuresettles", H, "recentWithoutForecast = forecast == nil", "recentWithoutForecast = false"),
    Mutant("timezonenotcompared", "RiskInputs.swift", "calendar.timeZone.identifier", "\"\""),
    Mutant("regionnotcompared", "RiskInputs.swift", "(calendar.locale ?? .autoupdatingCurrent).region", "Locale.Region?.none"),
    # The hunch notification: off, the day between two, the hours counted as now and ahead, the record
    # kept, and a record that can't be read.
    Mutant("hunchoffsends", HN, "hunchNotification.isOn", "true"),
    Mutant("hunchintervalignored", HN, "now.timeIntervalSince($0) >= Self.hunchAlertInterval", "true"),
    Mutant("hunchintervalanhour", HN, "24 * 60 * 60", "60 * 60"),
    # holding's last return: the first at that indent, as the record's catch indents its own deeper.
    Mutant("hunchnotholdingsends", HN, "        return nil", "        return true", mode="stmt", nth=0),
    Mutant("hunchforecastsaysnow", HN, "            return false", "            return true", mode="stmt", nth=3),
    Mutant("hunchnolookahead", HN, "12 * 60 * 60", "0"),
    Mutant("hunchrecordnotkept", HN, "                try await modelStore.keepHunchAlerts(updated).execute()", "", mode="stmt"),
    Mutant("hunchunreadablerecordsends", HN, "            return nil", "            return [:]", mode="stmt"),
    Mutant("hunchrevisionnotcompared", RD, "hunchNotification.isOn ? hunchStore.revision : nil", "Int?.none"),
    Mutant("hunchalertsnotsealed", SM, "!hunchAlerts.isEmpty", "false"),
    Mutant("hunchalertsdroppedbymodels", M, "kept.hunchAlerts", "[UUID: Date]()", nth=0),
    Mutant("hunchalertsdroppedwhileunreadable", M, "error.losesTheModel", "true"),
    Mutant("hunchalertslostfilethrows", M, "error.losesTheModel", "!error.losesTheModel"),
    # A hunch is told of again within the day once its conditions change (MT-88 review).
    Mutant("hunchalertignoresthreshold", "Hunch+AlertIdentifier.swift",
           "            withUnsafeBytes(of: condition.threshold.bitPattern.bigEndian) { bytes.append(contentsOf: $0) }", "", mode="stmt"),
    # The words: which side of a level, which way a change, a Fahrenheit level's offset, a humidity
    # level's percent.
    Mutant("hunchlevelside", HW, "condition.direction == .atOrBelow ? \"or lower\" : \"or higher\"", "condition.direction == .atOrBelow ? \"or higher\" : \"or lower\""),
    Mutant("hunchchangeway", HW, "condition.direction == .atOrBelow ? \"down\" : \"up\"", "condition.direction == .atOrBelow ? \"up\" : \"down\""),
    Mutant("hunchfahrenheitoffset", HW, "threshold * 9 / 5 + 32", "threshold * 9 / 5"),
    Mutant("hunchhumiditypercent", HW, "isChange ? \"\\(number(threshold, fractionLength: 1)) pts\" : \"\\(number(threshold, fractionLength: 1))%\"", "\"\\(number(threshold, fractionLength: 1)) pts\""),
    Mutant("hunchtitle", HW, "now ? \"Your hunch holds now\" : \"Your hunch holds in the forecast\"", "\"Your hunch holds now\""),
    Mutant("hunchturnoffnotkept", HP, "        defaults.set(false, forKey: Self.key)", "", mode="stmt"),
    Mutant("hunchturnonnotkept", HP, "        defaults.set(true, forKey: Self.key)", "", mode="stmt"),
    Mutant("hunchpreferenceonbydefault", HP, "defaults.bool(forKey: Self.key)", "defaults.object(forKey: Self.key) as? Bool ?? true"),
    # The switches that let the app use the calendar, the Health data and the medications (DataUse):
    # read as they stand, compared before the last risks are given again, and kept with each model,
    # which is fitted again under other switches.
    Mutant("calendarswitchunread", "DataUse.swift", "calendar.isOn", "true"),
    Mutant("healthswitchunread", "DataUse.swift", "health.isOn", "true"),
    Mutant("medicationswitchunread", "DataUse.swift", "medications.isOn", "true"),
    Mutant("switchesnotread", RD, "dataUseSwitches.now", "DataUse.allOn", nth=0),
    Mutant("switchesnotcompared", "RiskInputs.swift", "        self.dataUse = dataUse", "        self.dataUse = .allOn", mode="stmt"),
    # The fit's own read of them, once a pass as its reads begin, shared by every kind.
    Mutant("fitswitchesunread", R, "dataUseSwitches.now", "DataUse.allOn"),
    # A switch flipped during the training read: the model isn't kept, and each kind's is stamped
    # with the pass's value rather than the switches as that kind's fit began.
    Mutant("flipduringfitkept", RD, "dataUseSwitches.now == dataUse", "true"),
    Mutant("fitstampedwithswitchesofnow", RD, "reads.dataUse", "dataUseSwitches.now"),
    Mutant("switchesignoredforreuse", RD, "stored.dataUse == dataUse", "true"),
    Mutant(
        "switchesnotkept", RD,
        "StoredMigraineModel(\n                predictor: predictor, trainedThrough: trainedThrough, migrainesLogged: log.entries.count, alert: alert, dataUse: dataUse\n            )",
        "StoredMigraineModel(predictor: predictor, trainedThrough: trainedThrough, migrainesLogged: log.entries.count, alert: alert)",
    ),
    Mutant(
        "switcheslostwithalert", S,
        "StoredMigraineModel(predictor: predictor, trainedThrough: trainedThrough, migrainesLogged: migrainesLogged, alert: alert, dataUse: dataUse)",
        "StoredMigraineModel(predictor: predictor, trainedThrough: trainedThrough, migrainesLogged: migrainesLogged, alert: alert)",
    ),
    Mutant("unrecordedswitchesoff", S, "try container.decodeIfPresent(DataUse.self, forKey: .dataUse) ?? .allOn", "DataUse(calendar: false, health: false, medications: false)"),
    # The public initializer's, first in the file; the decoder's copy comes after it.
    Mutant("publicinitswitchesoff", S, ".allOn", "DataUse(calendar: false, health: true, medications: true)", nth=0),
    # The answers: Yes logs the kind and copies it to Health, No is kept sealed.
    Mutant("noatquestionstime", AH, "_MigraineRiskService.wholeHour(before: askedAt)", "askedAt"),
    Mutant("yesnothealth", AH, "HealthSync.save(entry, to: health, records: HealthSyncRecords(unkept: unkept, removals: removals), on: healthQueue)", "", mode="stmt"),
    Mutant("yesnotunkept", AH, "unkept.insert(entry)", "true"),
    # A Yes logs nothing the log already holds, nor twice for one question.
    Mutant("yesduplicatenotchecked", AH, "!logged.contains(where: { $0.kind.category == entry.kind.category })", "true"),
    Mutant("yesduplicateanykind", AH, "$0.kind.category == entry.kind.category", "true"),
    Mutant("yesduplicatewindowhalf", AH, "2 * RiskQuestionAnswer.duplicateWindow", "RiskQuestionAnswer.duplicateWindow"),
    Mutant("yesduplicatewindowafteronly", AH, "entry.start.addingTimeInterval(-RiskQuestionAnswer.duplicateWindow)", "entry.start"),
    Mutant("yesrandomidentifier", AH, "answer.question.entryIdentifier", "UUID()"),
    Mutant("duplicateleftunkept", AH, "unkept.remove(entry)", "", mode="stmt", nth=0),
    Mutant("failureleftunkept", AH, "unkept.remove(entry)", "", mode="stmt", nth=1),
    # A Yes that fails, and wasn't cancelled, tells the person where to log it.
    Mutant("unsavednottold", AH, "await Self.tellUnsaved(answer.question, through: notifications)", "", mode="stmt"),
    Mutant("cancelledyestold", AH, "!(error is CancellationError)", "true"),
    Mutant("unsavedaswatch", AH, ".iPhone", ".watch"),
    Mutant("yesasmigraine", AH, "answer.question.kind.kind", "PainKind.migraine"),
    Mutant("noasmigraine", AH, "answer.question.kind", "PainKind.migraine.category", nth=1),
    Mutant("negativesoverwritten", M, "(answers[kind] ?? []) + [hour]", "[hour]"),
    Mutant("modelsdropanswers", M, "kept.negativeAnswers", "[:]", nth=0),
    Mutant("hunchalertsdropanswers", M, "kept.negativeAnswers", "[:]", nth=1),
    Mutant("answersnotread", SM, "negativeAnswers = Dictionary(answers.map { ($0.kind, $0.hours) }, uniquingKeysWith: { _, later in later })", "negativeAnswers = [:]", mode="stmt"),
    # The quiet hours' preference.
    Mutant("quietdefaultnone", QP, "return .standard", "return .none", mode="stmt"),
    Mutant("quietpickhalf", QP, "defaults.set(quietHours.end, forKey: Self.endKey)", "", mode="stmt"),
    # The watch's movement: read for the fit and the risk, left out when it can't be, and then neither
    # the model nor the risk kept. Not planted: trainingMovement's reuse, as a second read gives the same
    # hours and only costs time.
    Mutant("trainingmovementdropped", H, "trainingMovementHours(hours: hours) ?? []", "[ReceivedMovementHour]()"),
    Mutant("recentmovementdropped", H, "movement ?? []", "[ReceivedMovementHour]()"),
    Mutant("movementnolookback", HH, "hours.lowerBound.addingTimeInterval(-TrainingSet.movementLookBack)", "hours.lowerBound"),
    Mutant("trainingmovementfailuresettles", H, "trainingWithoutMovement = movement == nil", "trainingWithoutMovement = false"),
    Mutant("recentmovementfailuresettles", H, "recentWithoutMovement = movement == nil", "recentWithoutMovement = false"),
    Mutant("fittedwithoutmovementkept", RD, "!reads.fittedWithoutMovement", "true"),
    Mutant("movementnotcompared", RD, "movementStore.revision", "0"),
    # The log as each kind's model reads it, and the No answers (MT-160).
    Mutant("lognotreadnow", R, "example.features.reading(log.painLog, now: now)", "example.features"),
    Mutant("logofthewholehour", R, "example.features.reading(log.painLog, now: now)", "example.features.reading(log.painLog, now: example.hour)"),
    Mutant("denialsnotread", NA, "store.negativeAnswers().execute()", "[PainKind.Category: [Date]]()"),
    Mutant("fittedwithoutanswerskept", RD, "!reads.negativeAnswers.wereLeftOut", "true"),
    Mutant("answersfailuresettles", R, "!reads.negativeAnswers.wereLeftOut", "true"),
    Mutant("answersnotreused", NA, "if let read { return try read.get() }", "", mode="stmt"),
    Mutant("lostanswerswaitedfor", NA, "error.losesTheModel", "false"),
    Mutant("cancelledanswersleftout", NA, "read = .failure(CancellationError())", "read = .success([:])", mode="stmt"),
    Mutant("denialsofanykind", KL, "negativeAnswers[kind] ?? []", "negativeAnswers.values.flatMap(\\.self)"),
    Mutant("changedatignored", KL, "entry.changedAt", "Date?.none"),
    Mutant("namedtriggerdropped", KL, "entry.triggers.other == nil ? [] : [.other]", "[]"),
]
