# Planted bugs for RemoteLogging; run with `just mutate RemoteLogging`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/RemoteLogging/<file>
# (or `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression.
# Every mutant must be caught; one that survives needs a test, or a note here saying why it is
# equivalent to the original.
#
# Known equivalent mutants (they survive by design): none.
#
# Not planted: _LogPolling. It calls OSLogClient's one process-wide client, which no test touches
# (it traps until set up, and a test's set-up would last the process); the shipper's tests pin what
# it is asked to do through the LogPolling seam, and the on-device check what it does.
#
# Not planted: RemoteLogDriver's iOS processLog override and its required init. The Mac test build
# compiles neither the first (OSLogClientDriverTests pins the Mac's twin through a real LogClient)
# nor calls the second (OSLogClient never makes a driver).
#
# Not planted: the send's own drop of what waits while the person doesn't share
# (`outbox = LogOutbox()` in send(_:)). The consent's next check, within 10 seconds, drops it too
# and sets the cut-off that keeps it from going; the send's drop only frees it sooner, and tells
# apart only a consent turned off and on again inside one check with a failed send's entries
# waiting, which no test can stage without reaching into the check's timing.
#
# Not planted: the timing constants (the consent's interval made shorter is planted; the batch's
# interval and the queue's buffer aren't). The tests advance the clock until what they wait for
# happens, so another batch interval changes when, not whether, and the buffer only bounds a flood
# no test makes. The cut-off's `>=` against `>` differs only for an entry logged at the very
# instant sharing was seen off, which no test can date.
#
# Occurrences picked with `nth=` (Sharing.swift's `isSharing` and `wasSharing`, _LogShipper's `100`,
# LogSender's `outbox = LogOutbox()`) count the declarations, labels and comments before them.
#
# Not planted: `driver.stopSharing()` as the run ends, and `queue.finish()` there. Once the run is
# cancelled nothing reads the queue, and the cancelled batches end by themselves.
#
# Not planted: RemoteLogLevel's raw values. A case's declaration takes neither switch (an
# expression's or a statement's), and FeatureFlags reads a string through them alone; the flag's
# name and its default are planted, and the level tests read each case from a vendor's string.
#
# Not planted: RemoteLogEntry's CodingKeys (`_time` and the rest): raw values must be literals, which
# a schema can't switch. The request test pins every key.

TESTS = ["RemoteLoggingTests"]

D = "RemoteLogDriver.swift"
H = "Sharing.swift"
X = "LogSender.swift"
R = "_LogShipper.swift"
O = "LogOutbox.swift"
I = "AxiomIngest.swift"
S = "AxiomIngestService.swift"
E = "RemoteLogEntry.swift"
C = "RemoteLogContext.swift"
L = "SentLogLine.swift"

# What Axiom took, recorded in a task of its own and inline in the send's.
RECORDING_TASK = r"""        await Task {
            do {
                try await sharingRecord.record(items).execute()
            } catch {
                Self.logger.notice("Recording what Axiom took failed: \(String(describing: error), privacy: .public)")
            }
        }.value"""
RECORDING_INLINE = r"""        do {
            try await sharingRecord.record(items).execute()
        } catch {
            Self.logger.notice("Recording what Axiom took failed: \(String(describing: error), privacy: .public)")
        }"""
L = "RemoteLogLevel.swift"

MUTANTS = [
    # What the driver queues.
    Mutant("ownentriessent", D, "subsystems.subtracting([Self.ownSubsystem])", "subsystems"),
    Mutant("everysubsystemsent", D, "subsystems.contains(subsystem)", "true"),
    Mutant("everylevelsent", D, "self == .notice || self == .error || self == .fault", "true"),
    Mutant("noticenotsent", D, "self == .notice || self == .error || self == .fault", "self == .error || self == .fault"),
    Mutant("faultnotsent", D, "self == .notice || self == .error || self == .fault", "self == .notice || self == .error"),
    Mutant("infosent", D, "self == .notice || self == .error || self == .fault", "self == .info || self == .notice || self == .error || self == .fault"),
    Mutant("ondevicesent", D, "category != Self.onDeviceCategory", "true"),
    # The remote flag's level, in an order where no mutant's new text holds a later one's old text.
    Mutant("noticedroppedatinfo", D, "return true", "return minimum() == .notice || self != .notice", mode="stmt"),
    Mutant("undefinedsentatdebug", D, "return false", "return minimum() == RemoteLogLevel.debug", mode="stmt"),
    Mutant("infoletsdebugthrough", D, "return minimum() == .debug", "return minimum() == .info || minimum() == .debug", mode="stmt"),
    Mutant("debugneversent", D, "return minimum() == .debug", "return false", mode="stmt"),
    Mutant("infosentatnotice", D, "return minimum() != .notice", "return true", mode="stmt"),
    Mutant("infodroppedatinfo", D, "return minimum() != .notice", "return minimum() == RemoteLogLevel.debug", mode="stmt"),
    # Whole statements, as an argument's label takes no switch; each an if expression, nested.
    Mutant("unknownreadsinfo", L, "FeatureFlag(\"remote-log-level\", default: .notice)",
           "FeatureFlag(\"remote-log-level\", default: .info)", mode="stmt"),
    Mutant("flagrenamed", L, "FeatureFlag(\"remote-log-level\", default: .notice)",
           "FeatureFlag(\"remote-log-levels\", default: .notice)", mode="stmt"),
    Mutant("shipperignoresflag", R, "flags.value(of: .remoteLogLevel)", ".notice"),
    Mutant("startmomentdropped", D, "date >= since", "date > since"),
    Mutant("beforestartsent", D, "date >= since", "true"),
    Mutant("driverignoresconsent", D, "isGranted()", "true"),
    Mutant("sharingneverstarts", D, "sharingSince.withLock { $0 = date }", "", mode="stmt"),
    Mutant("sharingstartsatdawn", D, "sharingSince.withLock { $0 = date }", "sharingSince.withLock { $0 = .distantPast }", mode="stmt"),
    Mutant("sharingneverstops", D, "sharingSince.withLock { $0 = nil }", "", mode="stmt"),
    Mutant("nofilters", D, "Set(sent.map { LogFilter.subsystem($0) })", "[]"),
    Mutant("driverrenamed", D, "Self.ownSubsystem", "\"Driver\"", nth=1),
    Mutant("macoverridesilent", D, "process(level: level, subsystem: subsystem, category: category, date: date, message: message)", "", mode="stmt", nth=0),
    # Following the consent.
    Mutant("noinitialcheck", H, "isSharing = await check(wasSharing: isSharing)", "", mode="stmt", nth=0),
    Mutant("notickcheck", H, "isSharing = await check(wasSharing: isSharing)", "", mode="stmt", nth=1),
    Mutant("nostopatend", H, "await polling.stop(driver)", "", mode="stmt", nth=0),
    Mutant("alwaysstopatend", H, "isSharing", "true", nth=5),
    Mutant("checkignoresconsent", H, "analytics.isGranted", "true"),
    Mutant("stopwhennevershared", H, "wasSharing", "true", nth=3),
    Mutant("offdriverkeepssharing", H, "driver.stopSharing()", "", mode="stmt", nth=1),
    Mutant("offnotstopped", H, "await polling.stop(driver)", "", mode="stmt", nth=1),
    Mutant("offkeepsoutbox", H, "await sender.drop(loggedBefore: Date())", "", mode="stmt"),
    Mutant("sharingrestartseachcheck", H, "!wasSharing", "true"),
    Mutant("neverstarted", H, "driver.startSharing(at: Date())", "", mode="stmt"),
    Mutant("pollingnotstarted", H, "await polling.start(driver)", "", mode="stmt"),
    Mutant("sharingforgotten", H, "return true", "return false", mode="stmt"),
    # The shipper's wiring and batches.
    Mutant("consentslower", R, ".seconds(10)", ".seconds(20)"),
    Mutant("consentfaster", R, ".seconds(10)", ".seconds(5)"),
    Mutant("batchsmaller", R, "100", "99", nth=1),
    Mutant("batchlarger", R, "100", "101", nth=1),
    Mutant("driverwithoutconsent", R, "analytics.isGranted", "true"),
    # What a send keeps and drops.
    Mutant("sendignoresconsent", X, "analytics.isGranted", "true"),
    Mutant("dropkeepsoutbox", X, "outbox = LogOutbox()", "", mode="stmt", nth=1),
    Mutant("nocutoff", X, "droppedBefore = date", "", mode="stmt"),
    Mutant("cutoffignored", X, "batch.filter { $0.time >= cutOff }", "batch"),
    Mutant("sentkept", X, "outbox = outbox.removing(sent: sending)", "", mode="stmt"),
    Mutant("failuredrops", X, "Self.logger.notice(\"Sending \\(sending.count) entries failed; they're kept for the next send\")", "outbox = LogOutbox()", mode="stmt"),
    Mutant("batchreplacesoutbox", X, "outbox = outbox.appending(loggedSinceCutOff, now: Date())", "outbox = LogOutbox().appending(loggedSinceCutOff, now: Date())", mode="stmt"),
    # The outbox's cap and order.
    Mutant("capacitysmaller", O, "1_000", "999"),
    Mutant("capacitylarger", O, "1_000", "1_001"),
    Mutant("ageshorter", O, "24 * 60 * 60", "23 * 60 * 60"),
    Mutant("agelonger", O, "24 * 60 * 60", "25 * 60 * 60"),
    Mutant("dayoldentrydropped", O, "$0.time >= oldestKept", "$0.time > oldestKept"),
    Mutant("noagelimit", O, "$0.time >= oldestKept", "true"),
    Mutant("newestdropped", O, "recent.suffix(Self.capacity)", "recent.prefix(Self.capacity)"),
    Mutant("newbeforeheld", O, "entries + newEntries", "newEntries + entries"),
    Mutant("removingwithoutcheck", O, "entries.starts(with: sent)", "true"),
    Mutant("removingnothing", O, "entries.starts(with: sent)", "false"),
    # The ingest's endpoint and setup.
    Mutant("wrongpath", I, "\"ingest\"", "\"ingests\""),
    Mutant("tokenuntrimmed", I, "(token ?? \"\").trimmingCharacters(in: .whitespacesAndNewlines)", "token ?? \"\""),
    Mutant("blanktokentaken", I, "!token.isEmpty", "true"),
    Mutant("malformedtokentaken", I, "(try? Credentials.bearer(token)) != nil", "true"),
    Mutant("anydatasettaken", I, "dataset.isDatasetName", "true"),
    Mutant("emptydatasettaken", I, "(1...128)", "(0...128)"),
    Mutant("longdatasettaken", I, "(1...128)", "(1...129)"),
    Mutant("hyphenrefused", I, "$0 == \"-\"", "false"),
    Mutant("underscorerefused", I, "$0 == \"_\"", "false"),
    Mutant("slashtaken", I, "$0 == \"_\"", "$0 == \"_\" || $0 == \"/\""),
    Mutant("nonasciitaken", I, "$0.isASCII", "true"),
    # The request.
    Mutant("nobearer", S, "request.headerFields.setValue(Authorization(try .bearer(token)))", "", mode="stmt"),
    Mutant("nolanguage", S, "request.headerFields.setValue(try AcceptLanguage(\"en\"))", "", mode="stmt"),
    Mutant("ratelimitnotretried", S, "true", "false", nth=0),
    Mutant("transportnotretried", S, "true", "false", nth=1),
    # The entry sent.
    Mutant("messagenotsent", E, "self.message = message", "self.message = category", mode="stmt"),
    Mutant("wrongsubsystem", E, "self.subsystem = subsystem", "self.subsystem = category", mode="stmt"),
    Mutant("wronglevel", E, "self.level = level", "self.level = .notice", mode="stmt"),
    Mutant("wrongtime", E, "time = date", "time = .distantPast", mode="stmt"),
    Mutant("levelname", E, "level.rawValue", "\"error\""),
    Mutant("nofraction", E, "true", "false"),
    Mutant("wrongfamily", E, "deviceFamily = context.deviceFamily", "deviceFamily = context.osVersion", mode="stmt"),
    Mutant("wrongversion", E, "appVersion = context.appVersion", "appVersion = context.osVersion", mode="stmt"),
    # The device's family.
    Mutant("iphoneother", C, "machine.hasPrefix(\"iPhone\")", "false"),
    Mutant("ipadother", C, "machine.hasPrefix(\"iPad\")", "false"),
    Mutant("watchother", C, "machine.hasPrefix(\"Watch\")", "false"),
    Mutant("macmodelother", C, "machine.hasPrefix(\"Mac\")", "false"),
    Mutant("armother", C, "machine == \"arm64\"", "false"),
    Mutant("intelother", C, "machine == \"x86_64\"", "false"),
    Mutant("othermac", C, "return \"Other\"", "return \"Mac\"", mode="stmt"),
    # The record of what was shared: each line Axiom took, as it was sent.
    Mutant("norecord", X, "await record(sending)", "", mode="stmt"),
    Mutant("recordinginline", X, RECORDING_TASK, RECORDING_INLINE),
    Mutant("levelwordslost", L, "case .string(\"error\")?: \"An error Headfront logged\"", "case .string(\"error\")?: \"A line Headfront logged\""),
    Mutant("unknownfirst", L, "(known + others)", "(others + known)"),
]
