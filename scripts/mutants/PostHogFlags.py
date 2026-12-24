# Planted bugs for PostHogFlags; run with `just mutate PostHogFlags`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/PostHogFlags/<file>
# (or `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression.
# Every mutant must be caught; one that survives needs a test, or a note here saying why it is
# equivalent to the original.
#
# Known equivalent mutants (they survive by design): none planted.
#
# Not planted: the host's password check (`percentEncodedPassword == nil`). URLComponents gives a
# URL with a password a user too, empty or not, so the user check refuses it first.
#
# Not planted: `schedule = RefreshSchedule()` once the person stops sharing. Without it the schedule
# keeps the last identifier, which the next opt-in never repeats (opting out forgets it), so the
# flags are asked for at once all the same; and the flags are forgotten again at each check while
# out, which forgets nothing more. Nor RefreshSchedule.isSharing's `next != nil` as `true`: the same
# extra forgetting before the first opt-in, of flags that were never fetched.
#
# Not planted: the consent's interval, and the default interval between evaluations (15 minutes).
# The tests step the clock until what they wait for happens, so another consent interval changes
# when, not whether; the default interval is a tuning no rule depends on, and the tests pass their
# own.
#
# Not planted: FlagsRequest's CodingKeys (`api_key` and the rest): raw values must be literals,
# which a schema can't switch. The request test pins every key. Nor Status.answers's switch: its
# cases are patterns, and every use of it is pinned through the stale and failed statuses.
#
# Not planted: the transport factory's URLSession settings, which no test reaches (every test
# registers a mocked transport), and the log lines.
#
# Occurrences picked with `nth=` count the declarations, labels and comments before them.

TESTS = ["PostHogFlagsTests"]

V = "PostHogVendor.swift"
F = "PostHogVendor+Failure.swift"
S = "FlagState.swift"
R = "FlagsResponse.swift"
Q = "FlagsRequest.swift"
C = "RefreshSchedule.swift"
K = "SentFlagCheck.swift"

MUTANTS = [
    # First, so the `true` it picks is still the first in the file: later mutants write more.
    # A request that may have reached PostHog sent again all the same.
    Mutant("dropnotresent", V, "true", "false", nth=0),
    # Setting up: the token and the host.
    Mutant("tokenuntrimmed", V, "projectToken.trimmingCharacters(in: .whitespacesAndNewlines)", "projectToken"),
    Mutant("emptytokentaken", V, "!projectToken.isEmpty", "true"),
    Mutant("personalkeytaken", V, "!projectToken.hasPrefix(\"phx_\")", "true"),
    Mutant("httptaken", V, "components.scheme?.lowercased() == \"https\"", "true"),
    Mutant("nohosttaken", V, "components.percentEncodedHost?.isEmpty == false", "true"),
    Mutant("usertaken", V, "components.percentEncodedUser == nil", "true"),
    Mutant("querytaken", V, "components.percentEncodedQuery == nil", "true"),
    Mutant("fragmenttaken", V, "components.percentEncodedFragment == nil", "true"),
    Mutant("slashesuntrimmed", V, "path.hasSuffix(\"/\")", "false"),
    Mutant("endpointastaken", V, "path.split(separator: \"/\").last != \"flags\"", "true"),
    Mutant("wrongendpoint", V, "path + \"/flags\"", "path + \"/decide\""),
    Mutant("firstversion", V, "\"v=2\"", "\"v=1\""),
    # The request and its answer.
    Mutant("nolanguage", V, "sent.headerFields.setValue(try AcceptLanguage(\"en\"))", "", mode="stmt"),
    Mutant("timeoutlonger", V, ".seconds(30)", ".seconds(31)"),
    Mutant("timeoutshorter", V, ".seconds(30)", ".seconds(29)"),
    Mutant("quotaignored", V, "answer.isQuotaLimited", "false"),
    Mutant("partialignored", V, "answer.isPartial", "false"),
    Mutant("everyfailureunreachable", V, "Outcome.failed(try PostHogVendor.Failure(error))", "Outcome.failed(.unreachable)"),
    # Following the person's consent.
    Mutant("noinitialcheck", V, "await check(analytics, on: clock, &schedule, interval: interval)", "", mode="stmt", nth=0),
    Mutant("notickcheck", V, "await check(analytics, on: clock, &schedule, interval: interval)", "", mode="stmt", nth=1),
    Mutant("neverforgotten", V, "schedule.isSharing", "false"),
    Mutant("forgettingforgetsnothing", V, "forget()", "", mode="stmt", nth=0),
    Mutant("alwaysdue", V, "schedule.isDue(for: anonymousID, at: now)", "true"),
    Mutant("nointerval", V, "now.advanced(by: interval)", "now"),
    Mutant("failureatinterval", V, "Self.retryInterval", "interval"),
    Mutant("retrysooner", V, ".seconds(60)", ".seconds(50)"),
    Mutant("retrylater", V, ".seconds(60)", ".seconds(70)"),
    # Why a request failed.
    Mutant("cancellationafailure", F, "error is CancellationError", "false"),
    Mutant("forbiddenunexpected", F, "code == 401 || code == 403", "code == 401"),
    Mutant("unauthorizedunexpected", F, "code == 401 || code == 403", "code == 403"),
    Mutant("ratelimitunexpected", F, "code == 429", "false"),
    Mutant("fivehundredunexpected", F, "code >= 500", "code > 500"),
    Mutant("servererrorunexpected", F, "code >= 500", "false"),
    Mutant("malformedunreachable", F, "error is ContentDecodingError", "false"),
    # What the vendor holds.
    Mutant("notreadyfails", S, "throw .notReady", "throw VendorError.failed", mode="stmt"),
    Mutant("failednotready", S, "throw .failed", "throw .notReady", mode="stmt"),
    Mutant("lateanswerkept", S, "generation == self.generation", "true"),
    Mutant("neverstale", S, "status.answers ? .stale(failure) : .failed(failure)", ".failed(failure)"),
    Mutant("alwaysstale", S, "status.answers ? .stale(failure) : .failed(failure)", ".stale(failure)"),
    Mutant("partialreplaces", S, "isPartial ? flags.merging(evaluated) { _, new in new } : evaluated", "evaluated"),
    Mutant("completemerges", S, "isPartial ? flags.merging(evaluated) { _, new in new } : evaluated", "flags.merging(evaluated) { _, new in new }"),
    Mutant("neverready", S, "status = .ready", "", mode="stmt"),
    Mutant("everykeychanged", S, "previous[$0] != flags[$0]", "true"),
    Mutant("nokeychanged", S, "previous[$0] != flags[$0]", "false"),
    Mutant("forgetkeepsgeneration", S, "generation += 1", "", mode="stmt"),
    Mutant("forgetkeepsflags", S, "flags = [:]", "", mode="stmt"),
    Mutant("forgetkeepsstatus", S, "status = .notLoaded", "", mode="stmt"),
    Mutant("forgetreportsnothing", S, "flags.keys.sorted()", "[String]()"),
    # Reading PostHog's answer.
    Mutant("quotanever", R, "quotaLimited?.contains(\"feature_flags\") == true", "false"),
    Mutant("neverpartial", R, "errorsWhileComputingFlags == true", "false"),
    Mutant("alwayspartial", R, "errorsWhileComputingFlags == true", "true"),
    Mutant("failedkept", R, "$0.value.failed != true", "true"),
    Mutant("novariant", R, "flag.variant.map(FlagValue.string)", "FlagValue?.none"),
    Mutant("alwayson", R, ".bool(flag.enabled)", ".bool(true)"),
    Mutant("nopayload", R, "flag.metadata?.payload.flatMap(\\.parsedPayload)", "nil"),
    Mutant("payloadunparsed", R, "flag.metadata?.payload.flatMap(\\.parsedPayload)", "flag.metadata?.payload"),
    Mutant("textpayloaddropped", R, "return self", "return nil", mode="stmt", nth=1),
    Mutant("writtennullkept", R, "parsed == .null ? nil : parsed", "parsed"),
    # The request's body.
    Mutant("geoipon", Q, "true", "false"),
    # When the flags are next due.
    Mutant("idchangeignored", C, "next.anonymousID != anonymousID", "false"),
    Mutant("duelate", C, "next.due <= now", "next.due < now"),
    Mutant("neverfirst", C, "return true", "return false", mode="stmt"),
    # The record of what was shared: each check PostHog answered, as the bytes sent, once.
    Mutant("checknotrecorded", V, "await record(body, in: sharingRecord)", "", mode="stmt"),
    Mutant("checkrecordedasusage", V, "kind: .flagCheck, sentAt", "kind: .usageEvent, sentAt"),
    Mutant("checkrecordedreencoded", V, "await record(body, in: sharingRecord)", "await record(Data(body.reversed()), in: sharingRecord)"),
    # What Settings shows of it: each member with its words.
    Mutant("geoipunexplained", K, "(\"geoip_disable\", ", "(\"geoip\", "),
    Mutant("checkothersdropped", K, "fields = (known + others).map", "fields = known.map"),
]
