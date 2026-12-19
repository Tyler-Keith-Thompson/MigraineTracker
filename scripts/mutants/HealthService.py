# Planted bugs for HealthService; run with `just mutate HealthService`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/HealthService/<file>
# (or `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression.
# Every mutant must be caught; one that survives needs a test, or a note here saying why it is
# equivalent to the original.
#
# Known equivalent mutants (they survive by design): none planted.
#
# Not planted, in _HealthStore.swift's iOS branch: the calls on HKHealthStore, the statuses and the
# error codes. Reaching them needs HealthKit's own answers: the test host has no HealthKit
# entitlement, so every call there fails, and no test can answer HealthKit's sheet. What the store
# builds for HealthKit and reads back (HKCategorySample.headache, NSPredicate.headaches(startedIn:)
# and headaches(syncIdentifier:), StoredHeadache(_:sourceBundleIdentifier:app:), and for the
# features HealthDataType.objectType, NSPredicate.samples(overlapping:), HealthSample(_:of:) over a
# category sample and HealthSample(_:) over a state of mind) is pinned by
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
    Mutant("unspecifiedreadmild", S, "severity = nil", "severity = .mild", mode="stmt"),
    Mutant("notpresentkept", S, "return nil", "severity = nil", mode="stmt"),
    Mutant("severereadmoderate", S, "severity = .severe", "severity = .moderate", mode="stmt"),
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
    Mutant("samplesreadunasked", S, "guard status == .unnecessary else { return HealthSamples() }", "", mode="stmt"),
    Mutant("sampleslastkindonly", S, "HealthDataType.allCases", "Array(HealthDataType.allCases.suffix(1))"),
    Mutant("sampleskindsswapped", S, "            samples[type] = try await featureSamples(of: type, in: interval)", "            samples[HealthDataType.allCases.first ?? type] = try await featureSamples(of: type, in: interval)", mode="stmt"),
    # The original, in the else branch: sampleskindsswapped's new text holds the first copy.
    Mutant("samplesintervalwidened", S, "try await featureSamples(of: type, in: interval)", "try await featureSamples(of: type, in: DateInterval(start: interval.start, duration: interval.duration + 1))", nth=1),
    Mutant("samplesnotcancelledbetweenkinds", S, "            try Task.checkCancellation()", "", mode="stmt"),
    # The store's own answers while reading them.
    Mutant("samplesrestrictionthrows", S, "                return HealthSamples()", "                throw HealthServiceError.unavailable", mode="stmt"),
    # The second copy: featureothererrorkept's new text holds the first.
    Mutant("samplesothererrorkept", S, "                throw HealthServiceError.cannotRead", "                throw HealthServiceError.cannotAuthorize", mode="stmt", nth=1),
    # The second copy: featurecancellationfails' else branch holds the first.
    Mutant("samplescancellationfails", S, "                throw CancellationError()", "                throw HealthServiceError.cannotRead", mode="stmt", nth=1),
    # The second copy: the first is samplesrestrictionthrows' else branch, whose line holds it.
    Mutant("samplesunaskedthrows", S, "            return HealthSamples()", "            throw HealthServiceError.notAuthorized", mode="stmt", nth=1),
    # The second copy: the first is inside the headache read's "                return []".
    Mutant("refusedkindthrows", S, "            return []", "            throw HealthServiceError.notAuthorized", mode="stmt", nth=1),
    # Samples of no kind kept as none.
    Mutant("emptykindskept", HS, "samples.filter { !$0.value.isEmpty }", "samples"),
    # The stand-in store's feature calls.
    Mutant("standinfeaturestatussilent", H, "        throw HealthServiceError.unavailable", "        return .unnecessary", mode="stmt", nth=5),
    Mutant("standinsamplesnone", H, "        throw HealthServiceError.unavailable", "        return []", mode="stmt", nth=7),
]
