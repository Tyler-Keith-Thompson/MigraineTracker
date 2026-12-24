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
# URL checks one by one, past the ones the refused-host cases pin; the tracker's monotonic clock,
# which differs from the system's only when the device's clock is set back, which no test can do;
# and the taken ledger's forgetting of an item once read, as an item left behind is read again only
# by a batch of the same record, which the record keeps once by its identifier.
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
I = "AnonymousIDStore.swift"
L = "AnonymousIDTimeline.swift"
K = "TakenEvents.swift"
M = "MonotonicTimestamps.swift"
E = "PostHogBatchEncoder.swift"
D = "PostHogDestination.swift"
T = "RESTServiceHTTPTransport.swift"
X = "SentUsageEvent.swift"
P = "EventExplanation.swift"

# The record of what PostHog took, written in a task of its own and inline in the delivery's.
RECORDING_TASK = r"""        await Task {
            do {
                try await sharingRecord.record(items).execute()
            } catch {
                logger.notice("Recording what PostHog took failed: \(String(describing: error), privacy: .public)")
            }
        }.value"""
RECORDING_INLINE = r"""        do {
            try await sharingRecord.record(items).execute()
        } catch {
            logger.notice("Recording what PostHog took failed: \(String(describing: error), privacy: .public)")
        }"""

# What the encoder notes PostHog was sent: each item, and the statement noting them.
NOTED_ITEM = "SharedItem(id: recordID, destination: .postHog, kind: .usageEvent, sentAt: sentAt, json: Data(json.utf8))"
NOTED = "taken.took(zip(request.recordIDs, written).map { recordID, json in\n            " + NOTED_ITEM + "\n        })"

# The event's fields: the envelope, then its own properties, then those PostHog's library adds.
OWN_FIELDS = "own.map { SharedField(name: $0, value: properties[$0]?.text ?? \"\", meaning: explanation?.properties[$0] ?? Self.unexplained) }"
ADDED_FIELDS = "added.map { SharedField(name: $0, value: properties[$0]?.text ?? \"\", meaning: Self.meaning(of: $0)) }"
OWN_THEN_ADDED = "fields = envelope\n            + " + OWN_FIELDS + "\n            + " + ADDED_FIELDS
ADDED_THEN_OWN = "fields = envelope\n            + " + ADDED_FIELDS + "\n            + " + OWN_FIELDS

MUTANTS = [
    # The person's choice, read and kept.
    Mutant("readsgranted", C, "defaults.bool(forKey: Self.key)", "true"),
    Mutant("startsgranted", C, "Consent(Self.statuses(granted: granted))", "Consent(Self.statuses(granted: true))"),
    Mutant("startsdenied", C, "Consent(Self.statuses(granted: granted))", "Consent(Self.statuses(granted: false))"),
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
    Mutant("nostore", C, "Tracker(store: $0, consent: consent, enrichers: enrichers, now: now)", "Tracker(consent: consent, enrichers: enrichers, now: now)"),
    Mutant("finishdoesnotwait", C, "await delivering.value", "", mode="stmt"),
    Mutant("synchronizedoesnotflush", C, "await tracker.flush()", "", mode="stmt"),
    # Each batch handed on to the app's destination.
    Mutant("nothinghandedon", A, "try await destination.receive(batch).execute()", "", mode="stmt"),
    # The server: PostHog, fanned out to beside the device's destination.
    Mutant("noserver", C, "AnalyticsDestinationAdapter(destination: _server.wrappedValue)", "AnalyticsDestinationAdapter(destination: _destination.wrappedValue)"),
    # The anonymous identifiers: a timeline kept beside the choice, an identifier while sharing is on.
    Mutant("idnotkept", I, "defaults.set(data, forKey: Self.key)", "_ = data", mode="stmt"),
    Mutant("idkeyrenamed", I, "\"usageAnalyticsAnonymousIDs\"", "\"anonymousIDs\""),
    Mutant("earliernotmoved", I, "AnonymousIDTimeline().starting(earlier, at: .distantPast)", "AnonymousIDTimeline()"),
    # The second removal, once the earlier identifier is moved (the first is when there is none).
    Mutant("earlierkept", I, "defaults.removeObject(forKey: Self.earlierKey)", "_ = Self.earlierKey", mode="stmt", nth=1),
    Mutant("noidonlaunch", C, "granted ? timeline.current ?? UUID() : nil", "timeline.current"),
    Mutant("newidonlaunch", C, "granted ? timeline.current ?? UUID() : nil", "granted ? UUID() : nil"),
    Mutant("noidonoptin", C, "anonymousIDs.keep(timeline.starting(timeline.current ?? UUID(), at: timestamps.next()))", "", mode="stmt"),
    Mutant("idnotgivenup", C, "anonymousIDs.keep(timeline.starting(nil, at: timestamps.next()))", "", mode="stmt"),
    Mutant("newidignored", C, "anonymousIDs.keep(timeline.starting(UUID(), at: timestamps.next()))", "", mode="stmt"),
    Mutant("newidwhileoff", C, "guard timeline.current != nil else { return }", "", mode="stmt"),
    # Each new identifier in a session of its own: opting in (the first endSession) and a new one (the second).
    Mutant("sessiongoesonpastoptin", C, "tracker.endSession()", "", mode="stmt", nth=0),
    Mutant("sessiongoesonpastnewid", C, "tracker.endSession()", "", mode="stmt", nth=1),
    Mutant("sessionendedwhilesharing", C, "timeline.current == nil", "timeline.current != nil"),
    # The timeline: each record under the period it was tracked in.
    Mutant("periodfirst", L, "periods.last { $0.start <= date }", "periods.first { $0.start <= date }"),
    Mutant("periodafter", L, "periods.last { $0.start <= date }", "periods.last { $0.start < date }"),
    Mutant("everychangekept", L, "guard id != current else { return self }", "", mode="stmt"),
    Mutant("nocapacity", L, "timeline.periods = Array(timeline.periods.suffix(Self.capacity))", "", mode="stmt"),
    Mutant("clockgoesback", M, "last = now > last ? now : Date(timeIntervalSinceReferenceDate: last.timeIntervalSinceReferenceDate.nextUp)", "last = now"),
    Mutant("clockrepeats", M, "Date(timeIntervalSinceReferenceDate: last.timeIntervalSinceReferenceDate.nextUp)", "last"),
    # Each record under the identifier it was tracked under, none outside one.
    Mutant("currentid", E, "timeline.period(at: record.timestamp)?.id", "timeline.current"),
    Mutant("iduppercase", E, "id.uuidString.lowercased()", "id.uuidString"),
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
    # The record of what was shared: each event PostHog took, byte for byte as it went, recorded
    # before the batch counts as taken, once.
        Mutant("recordedlate", D, "await Self.record(taken.items(of: batch.map(\\.id)), in: sharingRecord)", "let items = taken.items(of: batch.map(\\.id))\n            Task { await Self.record(items, in: sharingRecord) }", mode="stmt"),
    Mutant("recordinginline", D, RECORDING_TASK, RECORDING_INLINE, mode="stmt"),
    # The second: recordinginline, before it, writes the same statement into its if.
    Mutant("norecording", D, "try await sharingRecord.record(items).execute()", "", mode="stmt", nth=1),
    Mutant("nobodycheck", E, "envelope.body(of: written).body == request.body.body", "true"),
    # The whole statement, so the item is never noted.
    Mutant("nothingnoted", E, NOTED, "", mode="stmt"),
    Mutant("randomitemid", E, NOTED_ITEM, NOTED_ITEM.replace("id: recordID, ", "")),
    Mutant("notwritten", E, "taken.wrote(json.minified, for: record.id)", "", mode="stmt"),
    Mutant("writtenpretty", E, "taken.wrote(json.minified, for: record.id)", "taken.wrote(json.minified + \" \", for: record.id)"),
    Mutant("partialwritten", K, "written.count == recordIDs.count ? written : nil", "written"),
    # Each event's words: the app's own and the library's, a screen view by its own name.
    Mutant("nolibrarywords", P, "appEvents[name] ?? libraryEvents[name]", "appEvents[name]"),
    Mutant("noappwords", P, "appEvents[name] ?? libraryEvents[name]", "libraryEvents[name]"),
    Mutant("screennotmapped", X, "name == \"$screen\" ? PostHogBatchEncoder.screenViewed : name", "name"),
    Mutant("envelopecut", X, "[\"event\", \"distinct_id\", \"timestamp\", \"uuid\"]", "[\"event\"]"),
    # The whole statement, the added properties before the event's own.
    Mutant("addedfirst", X, OWN_THEN_ADDED, ADDED_THEN_OWN, mode="stmt"),
]
