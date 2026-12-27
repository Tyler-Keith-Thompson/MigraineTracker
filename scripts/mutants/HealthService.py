# Planted bugs for HealthService; run with `just mutate HealthService`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/HealthService/<file>
# (or `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression.
# Every mutant must be caught; one that survives needs a test, or a note here saying why it is
# equivalent to the original.
#
# Known equivalent mutants (they survive by design): none planted. Not planted as equivalent:
# featureSamples(of:in:)'s cancellation check after a kind fails, which only keeps a cancellation from
# being logged as a failed kind (the loop's check before the next kind, or healthSamples(in:)'s after
# the last, throws CancellationError either way), and the stand-in store's featureRequestStatus(of:)
# (see below).
#
# Not planted, in _HealthStore.swift's iOS branch: the calls on HKHealthStore, the statuses and the
# error codes. Reaching them needs HealthKit's own answers: the test host has no HealthKit
# entitlement, so every call there fails, and no test can answer HealthKit's sheet. What the store
# builds for HealthKit and reads back (HKCategorySample.headache, NSPredicate.headaches(startedIn:)
# and headaches(syncIdentifier:), StoredHeadache(_:sourceBundleIdentifier:app:), and for the
# features HealthDataType.objectType, NSPredicate.samples(overlapping:), HealthSample(_:of:) over a
# category sample and HealthSample(_:) over a state of mind, and for the medications
# StoredMedicationDose.LogStatus(_:) and MedicationDose.ScheduleType(_:) over HealthKit's) is pinned by
# HealthKitTranslationTests, which run in the simulator alone (HealthServiceTestsSimulator), and a
# simulator target's mutants are never cached (PT-174), so every `just mutate` would rebuild and
# rerun them all; they aren't planted. The same holds for HealthServiceError.translating(healthKitError:
# otherwise:), the store's error translation (a user-cancelled query as CancellationError), which
# HealthKitTranslationTests pin there. The stand-in store's mutants below are caught on the Mac,
# where it is the production one.
#
# HealthService.pins.json beside this file names the tests that caught each mutant; `just mutate`
# writes it, and it is committed. LIMIT, when set, is how many seconds a bundle may run under a
# mutant before it counts as caught (120 by default).

TESTS = ["HealthServiceTests"]

S = "HealthService.swift"
H = "_HealthStore.swift"
HS = "HealthSamples.swift"
HE = "Headache.swift"
M = "HealthService+Medications.swift"
FS = "HealthStore+FeatureSamples.swift"
HU = "HealthUsePreference.swift"
MU = "MedicationUsePreference.swift"

MUTANTS = [
    # Whether to ask.
    Mutant("unavailableasks", S, "            guard store.isHealthDataAvailable else { return false }", "", mode="stmt"),
    Mutant("unknownasks", S, "status == .shouldRequest", "status != .unnecessary"),
    # Each mutant writes its `old` into its own else branch, so a later `old` that an earlier one
    # contains counts that copy too; these are ordered so each `nth` names the occurrence meant.
    Mutant("readfallback", S, ".cannotRead", ".cannotSave", nth=0),
    Mutant("askfallback", S, ".cannotAuthorize", ".cannotDelete", nth=0),
    Mutant("requestfallback", S, ".cannotAuthorize", ".cannotDelete", nth=1),
    Mutant("deletefallback", S, ".cannotDelete", ".cannotSave", nth=2),
    Mutant("savefallback", S, ".cannotSave", ".cannotDelete", nth=0),
    # Asking.
    Mutant("requestwithoutdata", S, "            guard store.isHealthDataAvailable else { throw HealthServiceError.unavailable }", "", mode="stmt", nth=0),
    Mutant("requestskipped", S, "            try await store.requestHeadacheAuthorization()", "", mode="stmt"),
    # Writing.
    Mutant("writewithoutdata", S, "        guard isHealthDataAvailable else { throw HealthServiceError.unavailable }", "", mode="stmt"),
    Mutant("writewithoutaccess", S, "        guard headacheSharingStatus == .authorized else { throw HealthServiceError.notAuthorized }", "", mode="stmt"),
    # The guard's else holds the condition's copy from the mutant above; the condition is the first.
    Mutant("undeterminedwrites", S, "headacheSharingStatus == .authorized", "headacheSharingStatus != .denied", nth=0),
    Mutant("saveskipped", S, "                try await store.save(sample)", "", mode="stmt"),
    Mutant("deleteskipped", S, "                try await store.deleteHeadaches(syncIdentifier: entry.id.uuidString)", "", mode="stmt"),
    # The deletion's identifier comes first in the file, then the sample's; the mutant above copies
    # the deletion's into its else branch in place of the original.
    Mutant("deleteidentifier", S, "entry.id.uuidString", "UUID().uuidString", nth=0),
    Mutant("sampleidentifier", S, "entry.id.uuidString", "UUID().uuidString", nth=1),
    # The version: one for the start, and one more for each of the end and the severity.
    Mutant(
        "versionfromzero", S,
        "1 + (entry.end == nil ? 0 : 1) + (entry.severity == nil ? 0 : 1)",
        "(entry.end == nil ? 0 : 1) + (entry.severity == nil ? 0 : 1)",
    ),
    # The mutant above copies both counts into its own branch first; the original is the second copy.
    Mutant("endnotcounted", S, "(entry.end == nil ? 0 : 1)", "0", nth=1),
    Mutant("severitynotcounted", S, "(entry.severity == nil ? 0 : 1)", "0", nth=1),
    Mutant("endcountedbackwards", S, "(entry.end == nil ? 0 : 1)", "(entry.end == nil ? 1 : 0)", nth=1),
    # The read: a second past the end, so a headache that started at the end is in it.
    Mutant("readnotwidened", S, "interval.includingItsEnd", "interval"),
    Mutant("readwidenedless", S, "end.addingTimeInterval(1)", "end.addingTimeInterval(0.25)"),
    Mutant("endbeforestart", S, "max(entry.end ?? entry.start, entry.start)", "min(entry.end ?? entry.start, entry.start)"),
    # Likewise the second copy, in max(...), each time.
    Mutant("endignored", S, "entry.end ?? entry.start", "entry.start", nth=1),
    Mutant("openendlater", S, "entry.end ?? entry.start", "entry.end ?? entry.start.addingTimeInterval(1)", nth=1),
    Mutant("severitydropped", S, "HeadacheSeverity(entry.severity)", "HeadacheSeverity.unspecified"),
    Mutant("noseveritywrittenmild", S, "self = .unspecified", "self = .mild", mode="stmt"),
    Mutant("severewrittenmoderate", S, "self = .severe", "self = .moderate", mode="stmt"),
    # Errors.
    Mutant("storeerrorreplaced", S, "            throw error", "            throw fallback", mode="stmt"),
    # The third copy, in translating(otherwise:_:): featureAccess() and healthSamples(in:) hold the first two.
    Mutant("cancellationreplaced", S, "            throw CancellationError()", "            throw fallback", mode="stmt", nth=2),
    # Reading.
    Mutant("readwithoutdata", S, "            guard store.isHealthDataAvailable else { throw HealthServiceError.unavailable }", "", mode="stmt", nth=1),
    Mutant("unaskedreadthrows", S, "                return []", "                throw HealthServiceError.notAuthorized", mode="stmt"),
    Mutant("ownkept", S, "!$0.isFromThisApp", "true"),
    Mutant("outsidekept", S, "interval.contains($0.start)", "true"),
    Mutant("latestfirst", S, "$0.start < $1.start", "$0.start > $1.start"),
    Mutant("unspecifiedreadmild", HE, "severity = nil", "severity = .mild", mode="stmt"),
    Mutant("notpresentkept", HE, "return nil", "severity = nil", mode="stmt"),
    Mutant("severereadmoderate", HE, "severity = .severe", "severity = .moderate", mode="stmt"),
    # The stand-in store, the production one off iOS.
    Mutant("standinavailable", H, "false", "true"),
    Mutant("standinasksilent", H, "        throw HealthServiceError.unavailable", "", mode="stmt", nth=1),

    # Only migraines and headaches reach Health.
    Mutant("everykindsaved", S, "entry.kind.isHeadache", "true", nth=0),
    Mutant("everykinddeleted", S, "entry.kind.isHeadache", "true", nth=1),

    # Whether the person was asked for the features.
    Mutant("featuresunavailableasked", S, "guard store.isHealthDataAvailable else { return .unavailable }", "", mode="stmt"),
    Mutant("featuresrequestedwhennot", S, "status == .unnecessary ? .requested : .notRequested", ".requested"),
    Mutant("featuresnotrequestedwhenso", S, "status == .unnecessary ? .requested : .notRequested", ".notRequested"),
    # The store's own answers while finding out whether the person was asked.
    Mutant("featurerestrictionthrows", S, "                return .unavailable", "                throw HealthServiceError.unavailable", mode="stmt"),
    Mutant("featureunaskedthrows", S, "                return .notRequested", "                throw HealthServiceError.notAuthorized", mode="stmt"),
    Mutant("featureothererrorkept", S, "                throw HealthServiceError.cannotAuthorize", "                throw HealthServiceError.cannotRead", mode="stmt"),
    Mutant("featurecancellationfails", S, "                throw CancellationError()", "                throw HealthServiceError.cannotAuthorize", mode="stmt", nth=0),
    # Asking for them.
    Mutant("featureaskwithoutdata", S, "            guard store.isHealthDataAvailable else { throw HealthServiceError.unavailable }", "", mode="stmt", nth=2),
    Mutant("featureaskfallbackread", S, "HealthServiceError.translating(otherwise: .cannotAuthorize) {\n                try await store.requestFeatureAuthorization()\n            }", "HealthServiceError.translating(otherwise: .cannotRead) {\n                try await store.requestFeatureAuthorization()\n            }"),
    # After featureaskfallbackread, whose new text holds this one's old first.
    Mutant("featureasknothing", S, "                try await store.requestFeatureAuthorization()", "", mode="stmt", nth=1),
    # Reading them.
    Mutant("samplesreadwithoutdata", S, "guard store.isHealthDataAvailable else { return HealthSamples() }", "", mode="stmt"),
    # Whether the person answered the whole sheet, and each kind's own answer until they have.
    Mutant("sheetanswerednotread", FS, "try await featureRequestStatus() == .unnecessary", "false"),
    # The copy in sheetanswerednotread's expression, which runs when it is off.
    Mutant("sheetunansweredread", FS, "try await featureRequestStatus() == .unnecessary", "true", nth=0),
    Mutant("sheetunaskedthrows", FS, "            everyKindAsked = false", "            throw HealthServiceError.notAuthorized", mode="stmt"),
    Mutant("kindaskalways", FS, "!everyKindAsked", "true"),
    Mutant("kindasknotchecked", FS, "try await !wasAsked(about: type)", "false"),
    Mutant("kindunknownasked", FS, "featureRequestStatus(of: type) == .unnecessary", "featureRequestStatus(of: type) != .shouldRequest"),
    Mutant("kindunaskedthrows", FS, "            return false", "            throw HealthServiceError.notAuthorized", mode="stmt", nth=0),
    # A kind whose status HealthKit can't give: named unread, or read as one asked about. Each
    # takes the second `return false`: kindunaskedthrows' else branch holds the first's copy, and
    # kindstatusfailurethrows' else branch the second's.
    Mutant("kindstatusfailurethrows", FS, "            return false", "            throw HealthServiceError.cannotRead", mode="stmt", nth=1),
    Mutant("kindstatusfailureread", FS, "            return false", "            return true", mode="stmt", nth=1),
    Mutant("sampleslastkindonly", FS, "HealthDataType.allCases", "Array(HealthDataType.allCases.suffix(1))"),
    Mutant("sampleskindsswapped", FS, "                samples[type] = try await featureSamples(of: type, in: interval)", "                samples[HealthDataType.allCases.first ?? type] = try await featureSamples(of: type, in: interval)", mode="stmt"),
    # The original, in the else branch: sampleskindsswapped's new text holds the first copy.
    Mutant("samplesintervalwidened", FS, "try await featureSamples(of: type, in: interval)", "try await featureSamples(of: type, in: DateInterval(start: interval.start, duration: interval.duration + 1))", nth=1),
    # The first copy: the failed kind's check, indented further, comes after it.
    Mutant("samplesnotcancelledbetweenkinds", FS, "            try Task.checkCancellation()", "", mode="stmt", nth=0),
    # The store's own answers while reading them.
    Mutant("samplesrestrictionthrows", S, "                return HealthSamples()", "                throw HealthServiceError.unavailable", mode="stmt"),
    # The second copy: featureothererrorkept's new text holds the first.
    Mutant("samplesothererrorkept", S, "                throw HealthServiceError.cannotRead", "                throw HealthServiceError.cannotAuthorize", mode="stmt", nth=1),
    # The second copy: featurecancellationfails' else branch holds the first.
    Mutant("samplescancellationfails", S, "                throw CancellationError()", "                throw HealthServiceError.cannotRead", mode="stmt", nth=1),
    # A kind that fails: left out and named, a restriction or a cancellation still ending the read.
    Mutant("failedkindnotnamed", FS, "                unread.insert(type)", "", mode="stmt"),
    Mutant("failedkindthrows", FS, "                unread.insert(type)", "                throw HealthServiceError.cannotRead", mode="stmt"),
    Mutant("unreadkindsdropped", FS, "HealthSamples(samples, unreadKinds: unread)", "HealthSamples(samples)"),
    Mutant("kindrestrictionleftout", FS, "                throw HealthServiceError.unavailable", "                unread.insert(type)", mode="stmt"),
    Mutant("kindcancellationleftout", FS, "                throw CancellationError()", "                unread.insert(type)", mode="stmt"),
    Mutant("refusedkindthrows", FS, "            return []", "            throw HealthServiceError.notAuthorized", mode="stmt"),
    # Samples of no kind kept as none.
    Mutant("emptykindskept", HS, "samples.filter { !$0.value.isEmpty }", "samples"),
    Mutant("unreadkindsforgotten", HS, "self.unreadKinds = unreadKinds", "self.unreadKinds = []", mode="stmt"),
    Mutant("dosesdropunread", HS, "        HealthSamples(samples, medicationDoses: medicationDoses, unreadKinds: unreadKinds)", "        HealthSamples(samples, medicationDoses: medicationDoses)", mode="stmt"),
    Mutant("dosesdropsamples", HS, "        HealthSamples(samples, medicationDoses: medicationDoses, unreadKinds: unreadKinds)", "        HealthSamples(medicationDoses: medicationDoses, unreadKinds: unreadKinds)", mode="stmt"),
    # Other apps' headaches are read with the headaches' access, not the sheet's.
    # The stand-in store's feature calls.
    Mutant("standinfeaturestatussilent", H, "        throw HealthServiceError.unavailable", "        return .unnecessary", mode="stmt", nth=5),
    # featureRequestStatus(of:) (nth=6) isn't planted: the stand-in's featureRequestStatus() throws
    # first, so the read ends with no Health data before any kind's status is asked.
    Mutant("standinsamplesnone", H, "        throw HealthServiceError.unavailable", "        return []", mode="stmt", nth=8),

    # Which medications the person shares.
    Mutant("medsunavailableread", M, "guard store.isHealthDataAvailable else { return .unavailable }", "", mode="stmt"),
    Mutant("medsrestrictionthrows", M, "                return .unavailable", "                throw HealthServiceError.unavailable", mode="stmt"),
    Mutant("medsnoneasshared", M, "medications.isEmpty ? .noneShared : .shared(count: medications.count)", ".shared(count: medications.count)"),
    # The original, in the else branch: medsnoneasshared's new text holds the first copy.
    Mutant("medscountoff", M, "medications.count", "medications.count + 1", nth=1),
    Mutant("medsothererrorkept", M, "                throw HealthServiceError.cannotRead", "                throw HealthServiceError.cannotAuthorize", mode="stmt"),
    Mutant("medscancellationfails", M, "                throw CancellationError()", "                throw HealthServiceError.cannotRead", mode="stmt"),
    Mutant("medscancelledfailurecannotread", M, "                try Task.checkCancellation()", "", mode="stmt"),
    # Asking for them.
    Mutant("medsaskwithoutdata", M, "            guard store.isHealthDataAvailable else { throw HealthServiceError.unavailable }", "", mode="stmt"),
    Mutant("medsaskfallbackread", M, "HealthServiceError.translating(otherwise: .cannotAuthorize) {\n                try await store.requestMedicationAuthorization()\n            }", "HealthServiceError.translating(otherwise: .cannotRead) {\n                try await store.requestMedicationAuthorization()\n            }"),
    # After medsaskfallbackread, whose new text holds this one's old first.
    Mutant("medsasknothing", M, "                try await store.requestMedicationAuthorization()", "", mode="stmt", nth=1),
    # Reading the doses.
    Mutant("dosesdropped", M, "samples.with(medicationDoses: try await store.takenDoses(in: interval))", "samples"),
    Mutant("dosesnotcancelledafterkinds", S, "                try Task.checkCancellation()", "", mode="stmt"),
    # The checks in order: the access check's, the failed read's, then the one after the medications
    # (each `old` a tail of the longer-indented ones before it). Not planted: the failed read's check
    # (nth=1), which only keeps a cancellation from being logged as a failure: the doses then come
    # back as nil, and Afluent's execute() of a cancelled task throws CancellationError whatever its
    # body returns, so no caller can tell, and tests don't pin logs.
    Mutant("dosesnotcancelledaftermeds", M, "        try Task.checkCancellation()", "", mode="stmt", nth=2),
    # Doses that weren't read: an empty list rather than none, then read anyway.
    Mutant("dosesnonesharedasread", M, "        guard !medications.isEmpty else { return nil }", "        guard !medications.isEmpty else { return [] }", mode="stmt"),
    Mutant("dosesreadwithnoneshared", M, "        guard !medications.isEmpty else { return nil }", "", mode="stmt"),
    # A failed dose read: thrown, losing the kinds; a restriction kept apart from it.
    Mutant("dosesfailurethrows", M, "            return samples.withMedicationDosesUnread()", "            throw HealthServiceError.cannotRead", mode="stmt"),
    # A failed dose read not named unread, so a model is kept without them: the copy in
    # dosesfailurethrows' else branch.
    Mutant("dosesfailureunnamed", M, "samples.withMedicationDosesUnread()", "samples"),
    Mutant("dosesunreadflagfalse", HS, "HealthSamples(samples, unreadKinds: unreadKinds, medicationDosesUnread: true)", "HealthSamples(samples, unreadKinds: unreadKinds, medicationDosesUnread: false)"),
    # Refused doses as an empty list rather than none, before the mutants below add more `return
    # nil`s; a throw there would be equivalent, as a failed read leaves the doses out the same way.
    Mutant("dosesunaskedempty", M, "            return nil", "            return [MedicationDose]()", mode="stmt"),
    # medsrestrictionthrows' new text holds the first copy.
    Mutant("dosesrestrictionkeepskinds", M, "            throw HealthServiceError.unavailable", "            return samples", mode="stmt", nth=1),
    Mutant("dosescancellationleftout", M, "            throw CancellationError()", "            return samples", mode="stmt", nth=1),
    # Of a reminder's events, the latest alone.
    Mutant("dosesslotsignored", M, "doses\n            .latestOfEachScheduledDose", "doses"),
    Mutant("dosesslotearlierkept", M, "!dose.supersedes(self[kept])", "false"),
    Mutant("dosesslotearliest", M, "return date > other.date", "return date < other.date", mode="stmt"),
    Mutant("dosesslottietaken", M, "logStatus != .taken && other.logStatus == .taken", "false"),
    Mutant("dosesslotasneeded", M, "dose.scheduleType == .schedule", "dose.scheduleType == .asNeeded"),
    Mutant("dosesslotanymedication", M, "self.medication = dose.medication", "self.medication = MedicationConceptIdentifier(0)", mode="stmt"),
    Mutant("dosesslotanytime", M, "self.scheduledDate = scheduledDate", "self.scheduledDate = .distantPast", mode="stmt"),
    Mutant("dosesnottakenkept", M, "$0.logStatus == .taken", "true"),
    Mutant("dosesunsharedkept", M, "medications.contains($0.medication)", "true"),
    Mutant("dosesdate", M, "MedicationDose(date: $0.date, scheduleType: $0.scheduleType)", "MedicationDose(date: interval.start, scheduleType: $0.scheduleType)"),
    Mutant("dosesscheduletype", M, "MedicationDose(date: $0.date, scheduleType: $0.scheduleType)", "MedicationDose(date: $0.date, scheduleType: .asNeeded)"),
    Mutant("medsunaskedthrows", M, "            return []", "            throw HealthServiceError.notAuthorized", mode="stmt"),
    Mutant("dosesonlyempty", HS, "samples.isEmpty && (medicationDoses ?? []).isEmpty", "samples.isEmpty"),
    Mutant("medicationidentifiersalike", "MedicationConceptIdentifier.swift", "(other as? Self) == self", "true"),
    # The stand-in store's medication calls.
    Mutant("standinmedsasksilent", H, "        throw HealthServiceError.unavailable", "", mode="stmt", nth=9),
    Mutant("standinmedsnone", H, "        throw HealthServiceError.unavailable", "        return []", mode="stmt", nth=10),
    Mutant("standindosesnone", H, "        throw HealthServiceError.unavailable", "        return []", mode="stmt", nth=11),

    # The app's own switches (HealthService.swift): each stops its own reads, the other's left alone,
    # and one that is off reads as nothing shared, not as a failed read. The medications' statement
    # first, while its condition occurs once.
    Mutant("healthswitchignored", S, "healthUse.isOn", "true"),
    Mutant("healthswitchalwaysoff", S, "healthUse.isOn", "false"),
    Mutant("medicationswitchignored", S, "                guard medicationUse?.isOn == true else { return samples }", "", mode="stmt"),
    Mutant("medicationswitchoffdropskinds", S, "guard medicationUse?.isOn == true else { return samples }", "guard medicationUse?.isOn == true else { return HealthSamples() }", mode="stmt"),
    # The original, in medicationswitchoffdropskinds' else branch: its new text holds the first copy.
    Mutant("medicationswitchalwaysoff", S, "medicationUse?.isOn == true", "false", nth=1),
    # The ternary's empty samples: the guard's comes first, the restriction's catch after.
    Mutant("healthswitchoffunread", S, "HealthSamples()", "HealthSamples(unreadKinds: Set(HealthDataType.allCases))", nth=1),
    # The read of a few kinds: those kinds alone, and no medication.
    Mutant("fewkindsreadall", S, "reading(types, in: interval, medicationUse: nil)", "reading(Set(HealthDataType.allCases), in: interval, medicationUse: nil)"),
    # The original, in fewkindsreadall's else branch: its new text holds no copy of it.
    Mutant("fewkindsreaddoses", S, "reading(types, in: interval, medicationUse: nil)", "reading(types, in: interval, medicationUse: medicationUse)"),
    Mutant("everykindreadsnodoses", S, "reading(Set(HealthDataType.allCases), in: interval, medicationUse: medicationUse)", "reading(Set(HealthDataType.allCases), in: interval, medicationUse: nil)"),
    Mutant("kindsnotpicked", FS, "types.contains(type)", "true"),
    # The switches themselves (HealthUsePreference.swift, MedicationUsePreference.swift).
    Mutant("healthswitchoffbydefault", HU, "defaults.object(forKey: Self.key) as? Bool ?? true", "defaults.object(forKey: Self.key) as? Bool ?? false"),
    Mutant("healthswitchoffnotkept", HU, "        defaults.set(false, forKey: Self.key)", "", mode="stmt"),
    Mutant("healthswitchonnotkept", HU, "        defaults.set(true, forKey: Self.key)", "", mode="stmt"),
    Mutant("healthswitchoffnottold", HU, "        changes.send(false)", "", mode="stmt"),
    Mutant("healthswitchontoldoff", HU, "        changes.send(true)", "        changes.send(false)", mode="stmt"),
    Mutant("healthswitchkeyrenamed", HU, "\"healthUse\"", "\"healthUsed\""),
    Mutant("medicationswitchoffbydefault", MU, "defaults.object(forKey: Self.key) as? Bool ?? true", "defaults.object(forKey: Self.key) as? Bool ?? false"),
    Mutant("medicationswitchoffnotkept", MU, "        defaults.set(false, forKey: Self.key)", "", mode="stmt"),
    Mutant("medicationswitchonnotkept", MU, "        defaults.set(true, forKey: Self.key)", "", mode="stmt"),
    Mutant("medicationswitchoffnottold", MU, "        changes.send(false)", "", mode="stmt"),
    Mutant("medicationswitchontoldoff", MU, "        changes.send(true)", "        changes.send(false)", mode="stmt"),
    Mutant("medicationswitchkeyrenamed", MU, "\"medicationUse\"", "\"medicationUsed\""),
]
