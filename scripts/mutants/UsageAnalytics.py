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
# store's synchronize() from the client's, as an fsync leaves nothing a test can read; the
# adapter's catch clauses, which only log; the encoder's filter of `$`-prefixed and `distinct_id`
# properties, its refusal of a `$`-named event and the order its context overrides the event's
# properties in, as no event the app links has such a name or property; the transport's
# CancellationError translation, as HTTPDestination ends a cancelled delivery's retry on the
# cancelled wait either way; the drop reports' reader, which only drains them; and the setup's
# URL checks one by one, past the ones the refused-host cases pin.
# Two are equivalent where the tests run, so none is planted: reading Sensitive values into the
# body, as no event the app links has one; and dropping the application enricher, as the test
# runner's bundle has no version, so the app's version is missing with it or without it (the
# encoder's own $app_version is pinned through a context that holds one).
#
# UsageAnalytics.pins.json beside this file names the tests that caught each mutant; `just mutate`
# writes it, and it is committed. LIMIT, when set, is how many seconds a bundle may run under a
# mutant before it counts as caught (120 by default).

TESTS = ["UsageAnalyticsTests"]

C = "_AnalyticsClient.swift"
A = "AnalyticsDestinationAdapter.swift"
I = "AnonymousID.swift"
E = "PostHogBatchEncoder.swift"
D = "PostHogDestination.swift"
T = "RESTServiceHTTPTransport.swift"
X = "SentUsageEvent.swift"
P = "EventExplanation.swift"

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
    Mutant("nosessions", C, "[.sessions(), .application(), .operatingSystem()]", "[.application(), .operatingSystem()]"),
    Mutant("nooperatingsystem", C, "[.sessions(), .application(), .operatingSystem()]", "[.sessions(), .application()]"),
    Mutant("nostore", C, "Tracker(store: $0, consent: consent, enrichers: enrichers)", "Tracker(consent: consent, enrichers: enrichers)"),
    Mutant("finishdoesnotwait", C, "await delivering.value", "", mode="stmt"),
    Mutant("synchronizedoesnotflush", C, "await tracker.flush()", "", mode="stmt"),
    # Each batch handed on to the app's destination.
    Mutant("nothinghandedon", A, "try await destination.receive(batch).execute()", "", mode="stmt"),
    # The server: PostHog, fanned out to beside the device's destination.
    Mutant("noserver", C, "AnalyticsDestinationAdapter(destination: _server.wrappedValue)", "AnalyticsDestinationAdapter(destination: _destination.wrappedValue)"),
    # The anonymous identifier: kept once drawn, and drawn again once the person opts out.
    Mutant("idnotkept", I, "defaults.set(drawn.uuidString, forKey: Self.key)", "", mode="stmt"),
    Mutant("idkeyrenamed", I, "\"usageAnalyticsAnonymousID\"", "\"anonymousID\""),
    Mutant("idnotforgotten", C, "anonymousIdentifier.forget()", "", nth=0, mode="stmt"),
    Mutant("iduppercase", E, "anonymousID.current().uuidString.lowercased()", "anonymousID.current().uuidString"),
    # Every event anonymous, and what it carries.
    Mutant("personprofile", E, "properties[\"$process_person_profile\"] = .boolean(false)", "properties[\"$process_person_profile\"] = .boolean(true)", mode="stmt"),
    Mutant("geoip", E, "properties[\"$geoip_disable\"] = .boolean(true)", "properties[\"$geoip_disable\"] = .boolean(false)", mode="stmt"),
    Mutant("nolib", E, "properties[\"$lib\"] = .string(Self.library)", "", mode="stmt"),
    Mutant("libnamed", E, "\"headfront-traffluent\"", "\"traffluent\""),
    Mutant("nosessionid", E, "properties[\"$session_id\"] = .string(session.uuidString.lowercased())", "", mode="stmt"),
    Mutant("noappversion", E, "properties[\"$app_version\"] = .string(version)", "", mode="stmt"),
    Mutant("noosname", E, "properties[\"$os_name\"] = .string(operatingSystem.name)", "", mode="stmt"),
    Mutant("noosversion", E, "properties[\"$os_version\"] = .string(operatingSystem.version)", "", mode="stmt"),
    Mutant("noscreenkey", E, "properties[\"$screen_name\"] = .string(screen)", "", mode="stmt"),
    Mutant("screenkeptasname", E, "event = \"$screen\"", "event = record.name", mode="stmt"),
    Mutant("screenpropertykept", E, "properties.removeValue(forKey: \"screen\")", "properties[\"screen\"]"),
    Mutant("nouuid", E, "record.deduplicationID", "distinctID"),
    Mutant("notimestamp", E, ".string(timestamp)", ".string(\"\")"),
    # The destination's setup and endpoint.
    Mutant("tokennottrimmed", D, "projectToken.trimmingCharacters(in: .whitespacesAndNewlines)", "projectToken"),
    Mutant("emptytokentaken", D, "!projectToken.isEmpty", "true"),
    Mutant("personalkeytaken", D, "!projectToken.hasPrefix(\"phx_\")", "true"),
    Mutant("httptaken", D, "components.scheme?.lowercased() == \"https\"", "true"),
    Mutant("batchhosttaken", D, "path.split(separator: \"/\").last != \"batch\"", "true"),
    Mutant("nobatchpath", D, "path + \"/batch/\"", "path + \"/\""),
    # The transport: an error status is a response, and what can't be sent isn't sent again.
    Mutant("errorstatusok", T, "refusal.response ?? HTTPResponse(status: refusal.status)", "HTTPResponse(status: .ok)"),
    Mutant("invalidretried", T, "self = .invalidRequest(reason: \"RESTServiceError.invalidRequest\")", "self = .failed(reason: \"\")"),
    Mutant("noheaderfields", T, "sent.headerFields.append(contentsOf: headerFields)", "", mode="stmt"),
    # The record of what was shared: each event PostHog took, as it was sent, keys sorted.
    Mutant("norecording", E, "try await sharingRecord.record(items).execute()", "", mode="stmt"),
    Mutant("batchmissed", E, "object[\"batch\"] as? [Any]", "object[\"events\"] as? [Any]"),
    Mutant("keysunsorted", E, "options: [.sortedKeys, .withoutEscapingSlashes]", "options: [.withoutEscapingSlashes]"),
    # The anonymous ID read without drawing one, and forgotten for a new one.
    Mutant("idneverkept", I, "defaults.string(forKey: Self.key).flatMap(UUID.init(uuidString:))", "UUID?.none"),
    Mutant("newidkept", C, "decision.withLock { _ in anonymousIdentifier.forget() }", "", mode="stmt"),
    # Each event's words: the app's own and the library's, a screen view by its own name.
    Mutant("nolibrarywords", P, "appEvents[name] ?? libraryEvents[name]", "appEvents[name]"),
    Mutant("noappwords", P, "appEvents[name] ?? libraryEvents[name]", "libraryEvents[name]"),
    Mutant("screennotmapped", X, "name == \"$screen\" ? PostHogBatchEncoder.screenViewed : name", "name"),
    Mutant("envelopecut", X, "[\"event\", \"distinct_id\", \"timestamp\", \"uuid\"]", "[\"event\"]"),
    Mutant("addedfirst", X, "fields = envelope\n            + own.map", "fields = envelope\n            + added.map { SharedField(name: $0, value: \"\", meaning: \"\") }\n            + own.map"),
]
