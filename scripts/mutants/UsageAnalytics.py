# Planted bugs for UsageAnalytics; run with `just mutate UsageAnalytics`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/UsageAnalytics/<file>
# (or `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression.
# Every mutant must be caught; one that survives needs a test, or a note here saying why it is
# equivalent to the original.
#
# Known equivalent mutants (they survive by design): none planted. Not planted: the client's and
# the record store's `.cached` scopes, which only the app's one resolution relies on;
# NullDestination's empty work, which has nothing to break; the Mutex setGranted and isGranted
# take, as no test can make two calls interleave on demand
# (concurrentChoicesLeaveTheChoiceKeptAndTheOneTrackedByAlike checks the outcome); dropping the
# store's synchronize() from the client's, as an fsync leaves nothing a test can read; and the
# adapter's catch clauses, which only log.
#
# UsageAnalytics.pins.json beside this file names the tests that caught each mutant; `just mutate`
# writes it, and it is committed. LIMIT, when set, is how many seconds a bundle may run under a
# mutant before it counts as caught (120 by default).

TESTS = ["UsageAnalyticsTests"]

C = "_AnalyticsClient.swift"
A = "AnalyticsDestinationAdapter.swift"

MUTANTS = [
    # The person's choice, read and kept.
    Mutant("readsgranted", C, "defaults.bool(forKey: Self.key)", "true"),
    Mutant("startsgranted", C, "Self.statuses(granted: _defaults.wrappedValue.bool(forKey: Self.key))", "Self.statuses(granted: true)"),
    Mutant("startsdenied", C, "Self.statuses(granted: _defaults.wrappedValue.bool(forKey: Self.key))", "Self.statuses(granted: false)"),
    Mutant("choicenotkept", C, "defaults.set(granted, forKey: Self.key)", "", mode="stmt"),
    Mutant("keyrenamed", C, "\"usageAnalyticsGranted\"", "\"analyticsGranted\""),
    # The consent the tracker gates by.
    Mutant("grantignored", C, "consent.grant(.analytics)", "", mode="stmt"),
    Mutant("denyignored", C, "consent.deny(.analytics)", "", mode="stmt"),
    Mutant("analyticsalwaysgranted", C, "granted ? .granted : .denied", ".granted"),
    Mutant("analyticsundecided", C, "granted ? .granted : .denied", "granted ? .granted : .undecided"),
    # The other categories' statuses, by occurrence: the analytics status holds the first .denied.
    Mutant("advertisinggranted", C, ".denied", ".granted", nth=1),
    Mutant("functionalundecided", C, ".denied", ".undecided", nth=2),
    Mutant("personalizationgranted", C, ".denied", ".granted", nth=3),
    # The tracker and its delivery.
    Mutant("nosessions", C, "[.sessions()]", "[]"),
    Mutant("nostore", C, "Tracker(store: $0, consent: consent, enrichers: enrichers)", "Tracker(consent: consent, enrichers: enrichers)"),
    Mutant("finishdoesnotwait", C, "await delivering.value", "", mode="stmt"),
    Mutant("synchronizedoesnotflush", C, "await tracker.flush()", "", mode="stmt"),
    # Each batch handed on to the app's destination.
    Mutant("nothinghandedon", A, "try await destination.receive(batch).execute()", "", mode="stmt"),
]
