# Planted bugs for WatchTransfer; run with `just mutate WatchTransfer`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/WatchTransfer/<file>
# (or `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression.
# Every mutant must be caught; one that survives needs a test, or a note here saying why it is
# equivalent to the original.
#
# Known equivalent mutants (they survive by design): none planted.
#
# Not planted: the WatchConnectivity branch of _WatchSession.swift (activation, reachability, the
# delegate's callbacks, the transfers and messages themselves, the observation of pending content). Only a paired iPhone and watch
# reach it, and no test runs on them; the stand-in the Mac builds is planted below, and the gate the
# branch waits on (ActivationGate.swift) and the queue its deliveries pass through (DeliveryQueue.swift),
# which are apart from it so the Mac reaches them.
#
# Not planted: the locks around DeliveryQueue's yield and NewestReport's send, which order calls that
# land at once; no test can make two land so.
#
# Not planted: the catch around the resend schedule's initializer in MigraineSender.swift. Its
# literals pass every check the initializer makes, so no input reaches it.
#
# Not planted: the multiplier of the resend schedule as a separate mutant. `delayfixed` below pins
# that the second wait differs from the first, and eachFailureOfTheSameTransferWaitsTwiceAsLong pins
# the second at 60 seconds.
#
# Not planted: `Task.isCancelled` after Undo's wait. Cancelling the wait ends the sleep with an
# error, which returns nil before the check; the check covers only a cancellation that lands after
# the sleep returned, which no test can order.
#
# Not planted: `sendOnce` turned into `send` where the next tap sends the entry before it. The tap sends
# it in a task no one awaits, so no test can tell a second send that never comes from a late one.
#
# Not planted: the id in LastLogged.sendFailed, which differs from the entry's only when another was sent
# while the first's send was failing; then the later one could go twice, and the iPhone keeps it once.
#
# Not planted: the logging in each catch, which tests don't pin; nor NullRiskQuestionAnswerHandler,
# the default answer handler, which only logs.
#
# Not planted: the sorted keys of an answer's user info. Unsorted JSON takes the order of a
# dictionary, which changes from one process to the next, so the mutant would be caught in some runs
# and not others; the answer reads back the same either way.
#
# Not planted: the ties-to-lowest order in PressureReport's `<` on pressure alone beyond
# `reporttiehighest`; and the `if let report` in PressureReportReceiver.reports(), whose nil is the
# subject's first value before any report, which `reportsnil` and the "nothing before the first"
# test cover together.
#
# Not planted: PressureReportSender's end when the fills end (`cause != .fillsEnded`, and `Cause(fill:)`
# mapping an end to it). Every sender test that doesn't cancel ends its run by finishing the fills,
# so a mutant there would only hang each one until its time limit; `run` returning at all pins it.
#
# Not planted: the Keychain store's factory being unique (the store holds nothing, so a cached one
# reads the same), and the binary property-list format (a plain one reads back the same). Nor the
# SecItem calls in _SharedKeychain.swift (`data`, `set` with its add and retry, and finding the
# default group): the Keychain refuses an unsigned test process, so no test reaches them; the watch
# app's launch check (Apps/MigraineTrackerWatchLaunchTests, `just watch-smoke`) shows its build can
# keep an item in the shared group, and the dictionaries the calls pass and the prefix they read are
# planted below. Nor TimelineReloader.swift, which only calls WidgetKit.
#
# Not planted: the keeper's `return` on cancellation turned into `continue`. Once the keeper's task is
# cancelled, the receiver's reports() ends (its subscription's next() throws, which ends the stream),
# so the loop ends either way and run() returns. Dropping the `return` is planted
# (`reloadaftercancel`): the cancelled keep would then fall through to the reload.
#
# WatchTransfer.pins.json beside this file names the tests that caught each mutant; `just mutate`
# writes it, and it is committed. LIMIT, when set, is how many seconds a bundle may run under a
# mutant before it counts as caught (120 by default).

TESTS = ["WatchTransferTests"]

U = "MigraineEntry+UserInfo.swift"
B = "UUID+Bytes.swift"
C = "MigraineReceipt.swift"
R = "MigraineReceiver.swift"
I = "ReceivedMigraineIDs.swift"
S = "MigraineSender.swift"
L = "LastLogged.swift"
G = "ActivationGate.swift"
W = "WatchLogState.swift"
X = "_WatchSession.swift"
D = "Double+Bytes.swift"
P = "PressureReadingBatch.swift"
T = "PressureReport.swift"
A = "BarometerRecorder.swift"
K = "PressureReadingReceiver.swift"
N = "WatchInbox.swift"
O = "PressureReportSender.swift"
Q = "PressureReportReceiver.swift"
E = "PressureReportStore.swift"
F = "PressureReportKeeper.swift"
H = "KeychainPressureReportStore.swift"
Y = "_SharedKeychain.swift"
Z = "SharedKeychainError.swift"
AU = "RiskQuestionAnswer+UserInfo.swift"
AS = "RiskQuestionAnswerSender.swift"
J = "WatchSessionError+ContextRefusal.swift"
MB = "MovementHourBatch.swift"
MV = "MovementHourReceiver.swift"
BM = "MovementBookmark.swift"
MR = "MovementRecorder.swift"
RE = "MovementHourReader.swift"
PC = "PressureReport+Complications.swift"
PR = "PressureReportRequest.swift"
RQ = "PressureReportRequester.swift"
RS = "PressureReportResponder.swift"
WB = "WatchBackgroundDelivery.swift"
WM = "WatchMessage.swift"
DQ = "DeliveryQueue.swift"
MF = "WatchSessionError+MessageFailure.swift"
EN = "RecentEntries.swift"
RL = "RecentLog.swift"
RK = "RecentLogKeeper.swift"

MUTANTS = [
    # The user info a migraine travels in.
    Mutant("startkeyrenamed", U, '"start"', '"begin"'),
    Mutant("idcountloose", B, "bytes.count == 16", "bytes.count >= 16"),
    Mutant("datecountloose", U, "bytes.count == 8", "bytes.count >= 8"),
    Mutant("infiniteaccepted", U, "seconds.isFinite", "true"),
    Mutant("enddropped", U, "end = date", "end = nil", mode="stmt"),
    Mutant("endnotsent", U, "userInfo[UserInfoKey.end] = end?.bytes", "", mode="stmt"),
    Mutant("severitynotsent", U, "userInfo[UserInfoKey.severity] = severity?.name", "", mode="stmt"),
    Mutant("severitynotread", U, "userInfo[UserInfoKey.severity].flatMap(Severity.init(name:))", "nil"),
    Mutant("severitymisnamed", U, 'Data("moderate".utf8)', 'Data("mild".utf8)'),
    Mutant("littleendian", U, "timeIntervalSinceReferenceDate.bitPattern.bigEndian", "timeIntervalSinceReferenceDate.bitPattern.littleEndian"),
    Mutant("byteshiftwrong", U, "$0 << 8 | UInt64($1)", "$0 << 7 | UInt64($1)"),

    # The receipt the iPhone sends back.
    # The first "received" is in a comment.
    Mutant("receiptkeyrenamed", C, '"received"', '"id"', nth=1),

    # The iPhone's receiver.
    Mutant("deliverydropped", R, "await keep(userInfo)", "", mode="stmt"),
    Mutant("lookupelsewhere", R, "DateInterval(start: entry.start, duration: 0)", "DateInterval(start: .distantPast, duration: 0)"),
    Mutant("anysamestartskips", R, "kept.contains(where: { $0.id == entry.id })", "!kept.isEmpty"),
    Mutant("receivednotappended", R, "try await migraineLog.append(entry).execute()", "", mode="stmt"),
    Mutant("appendfailureacked", R, "try await migraineLog.append(entry).execute()", "try? await migraineLog.append(entry).execute()", mode="stmt"),
    Mutant("idsnotchecked", R, "try await receivedIDs.contains(entry.id).execute()", "false"),
    Mutant("idsnotinserted", R, "try await receivedIDs.insert(entry.id).execute()", "", mode="stmt"),
    Mutant("insertfailureacked", R, "try await receivedIDs.insert(entry.id).execute()", "try? await receivedIDs.insert(entry.id).execute()", mode="stmt"),
    Mutant("receiptnotsent", R, "try await session.transferUserInfo(MigraineReceipt(id: entry.id).userInfo).execute()", "", mode="stmt"),
    Mutant("receiptwrongid", R, "MigraineReceipt(id: entry.id)", "MigraineReceipt(id: UUID())"),

    # The identifiers the iPhone received.
    Mutant("idsforgotten", I, "self.ids = ids", "", mode="stmt"),
    Mutant("idsnotwritten", I, "try storage.write(ids)", "", mode="stmt"),
    Mutant("idsnotread", I, "return Set(starts.compactMap { UUID(bytes: data[$0 ..< $0 + 16]) })", "return []", mode="stmt"),
    Mutant("missingfileread", I, "FileManager.default.fileExists(atPath: url.path)", "true"),
    Mutant("nodirectory", I, "try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)", "", mode="stmt"),
    Mutant("unprotected", I, "[.atomic, .completeFileProtectionUntilFirstUserAuthentication]", "[.atomic]"),

    # The watch's sender. The cutoff's `wallClock.now` is the second; the tap's is the first.
    Mutant("cutoffnever", S, "wallClock.now", "Date.distantFuture", nth=1),
    Mutant("busytaplogs", S, "!state.isBusy", "true"),
    Mutant("previousnotsent", S, "Task { await sender.sendOnce(previous) }", "", mode="stmt"),
    Mutant("loggednottapsent", S, "return entry", "return nil", mode="stmt", nth=0),
    Mutant("keptnottapsent", S, "return entry", "return nil", mode="stmt", nth=1),
    Mutant("tapstartwrong", S, ".saving(MigraineEntry(start: wallClock.now, kind: kind))", ".saving(MigraineEntry(start: Date(timeIntervalSince1970: 0), kind: kind))"),
    Mutant("undowaitshort", S, "WatchLogState.undoTime", "Duration.seconds(9)"),
    Mutant("cancelledwaitkeeps", S,
           "// Cancelled: Undo was tapped, the button logged another, or the screen went away.\n                return nil",
           "return .kept(entry)",
           mode="stmt"),
    Mutant("keptnotsent", S, "await sendOnce(entry)", "", mode="stmt"),
    Mutant("unsentnotsent", S, "await send(entry)", "", mode="stmt"),
    # The second: keep(_:)'s comes first in the file.
    Mutant("savenotappended", S, "try await migraineLog.append(entry).execute()", "", mode="stmt", nth=1),
    Mutant("savefailurelogged", S, "return .failed(entry)", "return .logged(entry)", mode="stmt"),
    Mutant("undonotfromsave", S, "sender.lastLogged.undoDeadline(for: entry, startingWith: sender.newUndoDeadline)", "", mode="stmt"),
    Mutant("failedsendforgotten", S, "lastLogged.sendFailed(entry)", "", mode="stmt"),
    Mutant("senderperscreen", S, "Factory(scope: .cached) { _MigraineSender() as MigraineSender }", "Factory { _MigraineSender() as MigraineSender }"),
    Mutant("removenotremoving", S, "try await migraineLog.remove(entry).execute()", "", mode="stmt", nth=0),
    Mutant("notfoundnotremoved", S, "return .removed(entry)", "return .notRemoved(entry)", mode="stmt", nth=1),
    # The mutant before this one writes a `return .notRemoved(entry)` ahead of the catch-all's.
    Mutant("removefailureremoved", S, "return .notRemoved(entry)", "return .removed(entry)", mode="stmt", nth=1),
    Mutant("transfernotmade", S, "try await session.transferUserInfo(entry.userInfo).execute()", "", mode="stmt"),
    Mutant("sendernotactivating", S, "session.activate()", "", mode="stmt"),
    Mutant("unsentskipped", S, "await sendUnsent(startedBefore: cutoff)", "", mode="stmt"),
    Mutant("launchentrysent", S, "entry.start < cutoff", "true"),
    Mutant("outstandingresent", S, "!outstanding.contains(entry.id)", "true"),
    Mutant("outstandingunread", S, "return Set(outstanding.compactMap { try? MigraineEntry(userInfo: $0).id })", "return []", mode="stmt"),
    Mutant("receiptignored", S, "await removeReceived(userInfo)", "", mode="stmt"),
    Mutant("receiptnotremoving", S, "try await migraineLog.remove(entry).execute()", "", mode="stmt", nth=1),
    Mutant("receiptanyremoves", S, "$0.id == receipt.id", "true"),
    Mutant("failuresunread", S, "group.addTask { await resendFailed() }", "", mode="stmt"),
    Mutant("resendnever", S, "group.addTask { await resend(userInfo, after: delay) }", "", mode="stmt"),
    Mutant("resendnolimit", S, "retry < Self.resendLimit", "true"),
    Mutant("resendonemore", S, "retry < Self.resendLimit", "retry <= Self.resendLimit"),
    Mutant("triesnotcounted", S, "tries[userInfo] = retry + 1", "", mode="stmt"),
    Mutant("resendnowait", S, "try await clock.sleep(for: delay)", "", mode="stmt"),
    Mutant("delayfixed", S, "backoff.delay(forRetry: retry)", "backoff.delay(forRetry: 0)"),
    Mutant("firstdelayshort", S, ".seconds(30)", ".seconds(29)"),

    # What the sender remembers of the entry logged last.
    Mutant("undorestarts", L, "if let undo = held.undo, undo.id == entry.id { return undo.deadline }", "", mode="stmt"),
    Mutant("undoanyentrys", L, "undo.id == entry.id", "true"),
    Mutant("undonotremembered", L, "held.undo = (entry.id, deadline)", "", mode="stmt"),
    Mutant("sendagain", L, "held.sent = entry.id", "", mode="stmt"),
    Mutant("sendoneever", L, "held.sent != entry.id", "held.sent == nil"),

    # The state.
    Mutant("undotimeshort", W, "Duration.seconds(10)", "Duration.seconds(9)"),
    Mutant("exchangealways", W, "self == expected", "true"),

    # The gate every transfer waits on.
    Mutant("gatepassesactivating", G, "continue", "return", mode="stmt"),
    Mutant("gateignoresfailure", G, "throw error", "return", mode="stmt"),
    Mutant("gatenotmoved", G, "states.send(state)", "", mode="stmt"),

    # The stand-in session where WatchConnectivity doesn't exist. The first two throws in the file are
    # the watch's, in the WatchConnectivity branch.
    Mutant("standinupdates", X, "throw WatchSessionError.unsupported", "", mode="stmt", nth=2),
    Mutant("standinsends", X, "throw WatchSessionError.unsupported", "", mode="stmt", nth=3),
    Mutant("standinoutstanding", X, "throw WatchSessionError.unsupported", "return []", mode="stmt", nth=4),

    # The bytes a number travels as.
    Mutant("doublelittleendian", D, "bitPattern.bigEndian", "bitPattern.littleEndian"),
    Mutant("doubleanylength", D, "guard bytes.count == 8 else { return nil }", "", mode="stmt"),
    Mutant("doubleinfinite", D, "guard number.isFinite else { return nil }", "", mode="stmt"),

    # A batch of the watch barometer's readings.
    Mutant("batchkeepsunit", P, "reading.pressure.converted(to: .kilopascals)", "reading.pressure"),
    Mutant("batchkeepssource", P, ".barometer", "reading.source", nth=0),
    Mutant("batchanylength", P, "data.count.isMultiple(of: Self.readingByteCount)", "true"),
    Mutant("batchtimeaspressure", P, "bytes[start + 8 ..< start + Self.readingByteCount]", "bytes[start ..< start + 8]"),
    Mutant("batchwrongepoch", P, "Date(timeIntervalSinceReferenceDate: seconds)", "Date(timeIntervalSince1970: seconds)"),
    Mutant("batchdropslast", P, "stride(from: 0, to: bytes.count, by: Self.readingByteCount)", "stride(from: Self.readingByteCount, to: bytes.count, by: Self.readingByteCount)"),
    Mutant("isbatchalways", P, "userInfo[key] != nil", "true"),

    # The report the iPhone sends the watch.
    Mutant("reportanysource", T, "$0.source == .weather", "true"),
    Mutant("reportoldest", T, "($1.timestamp, $0.pressure) < ($0.timestamp, $1.pressure)", "($0.timestamp, $0.pressure) < ($1.timestamp, $1.pressure)"),
    Mutant("reporttiehighest", T, "($1.timestamp, $0.pressure) < ($0.timestamp, $1.pressure)", "($1.timestamp, $1.pressure) < ($0.timestamp, $0.pressure)"),
    Mutant("reportnochange", T, "PressureTendency(readings: weather, at: newest.timestamp).threeHourChange", "nil"),
    Mutant("reportkeepsunit", T, "self.pressure = pressure.converted(to: .hectopascals)", "self.pressure = pressure", mode="stmt"),
    Mutant("reportchangekeepsunit", T, "self.threeHourChange = threeHourChange?.converted(to: .hectopascals)", "self.threeHourChange = threeHourChange", mode="stmt"),
    Mutant("reportbadchangeignored", T, "Double(bigEndianBytes: bytes)", "Optional(Double(bigEndianBytes: bytes) ?? 0)", nth=0),
    Mutant("reportunitdefault", T, ".inchesOfMercury", "PressureUnit.hectopascals"),
    Mutant("reportchangenotsent", T, "context[Key.threeHourChange] = threeHourChange?.value.bigEndianBytes", "", mode="stmt"),
    Mutant("reporttrendless", T, "PressureTendency.Trend(threeHourChange: threeHourChange?.value)", "PressureTendency.Trend(threeHourChange: nil)"),

    # The watch's recorder.
    Mutant("recordereveryreading", A, "$0.admit(reading.timestamp)", "true"),
    Mutant("recorderbigbatches", A, ".count(Self.batchSize)", ".count(Self.batchSize + 1)"),
    Mutant("recordernoflush", A, "admit.finish()", "", mode="stmt"),
    Mutant("recordernotsent", A, "try await session.transferUserInfo(PressureReadingBatch(readings: readings).userInfo).execute()", "", mode="stmt"),
    Mutant("recorderdetached", A, "await sending.value", "", mode="stmt"),
    Mutant("recordernotcached", A, ".cached", "Scope.unique as Scope"),

    # The iPhone's keeping of the watch's readings.
    Mutant("readingsnotappended", K, "try await history.append(unheld).execute()", "", mode="stmt"),
    Mutant("readingsheldignored", K, "!held.contains($0)", "true"),
    Mutant("readingsduplicateskept", K, "unheld.removeDuplicates()", "", mode="stmt"),
    Mutant("readingsemptyappended", K, "!unheld.isEmpty", "true"),
    Mutant("readingsspanlatest", K, "DateInterval(start: earliest, end: latest)", "DateInterval(start: latest, end: latest)"),
    Mutant("readingsspanearliest", K, "DateInterval(start: earliest, end: latest)", "DateInterval(start: earliest, end: earliest)"),
    Mutant("readingsemptyread", K, "batch.span", "Optional(batch.span ?? DateInterval())"),

    # The iPhone's one reader of what the watch sends.
    Mutant("inboxnotactivating", N, "session.activate()", "", mode="stmt"),
    Mutant("inboxallmigraines", N, "PressureReadingBatch.isBatch(userInfo)", "false"),
    Mutant("inboxallreadings", N, "PressureReadingBatch.isBatch(userInfo)", "true"),
    Mutant("inboxreadingsdropped", N, "await readings.receive(try PressureReadingBatch(userInfo: userInfo))", "_ = try PressureReadingBatch(userInfo: userInfo)", mode="stmt"),
    Mutant("inboxnotwaiting", N, "await readings.receive(try PressureReadingBatch(userInfo: userInfo))",
           "let batch = try PressureReadingBatch(userInfo: userInfo)\n                Task { await readings.receive(batch) }", mode="stmt"),

    # The iPhone's sending of the report.
    Mutant("sendernotfirst", O, "_ = try await newestReport().execute()", "", mode="stmt", nth=0),
    Mutant("sendernotafterfill", O, "_ = try await newestReport().execute()", "", mode="stmt", nth=1),
    Mutant("senderresendssame", O, "report != sent.last", "true"),
    Mutant("sendernotremembering", O, "sent.record(report)", "", mode="stmt"),
    Mutant("sendershortspan", O, "25 * 60 * 60", "24 * 60 * 60"),
    Mutant("senderfuturespan", O, "DateInterval(start: now.addingTimeInterval(-Self.span), end: now)", "DateInterval(start: now, end: now.addingTimeInterval(Self.span))"),
    Mutant("sendernotsending", O, "try await session.updateApplicationContext(stamped.applicationContext).execute()", "", mode="stmt"),
    Mutant("senderunstamped", O, "report.sent(at: now)", "report"),
    Mutant("sendernopicks", O, "unitPreference.unitUpdates()", "AsyncStream<PressureUnit> { $0.finish() }"),

    # The watch's keeping of the newest report.
    Mutant("reportsnotkept", Q, "newest.take(try PressureReport(applicationContext: contents))", "_ = try PressureReport(applicationContext: contents)", mode="stmt"),
    Mutant("reportsneverend", Q, "reports.send(completion: .finished)", "", mode="stmt"),
    Mutant("reportsnil", Q, "return report", "", mode="stmt"),
    Mutant("reportreceivernotcached", Q, ".cached", "Scope.unique as Scope"),
    # The migraine risk the report carries.
    Mutant("risknotinit", T, "self.risk = risk", "self.risk = nil", mode="stmt"),
    Mutant(
        "risknotread", T,
        "context[Key.risk].flatMap { String(bytes: $0, encoding: .utf8) }.flatMap(RiskLevel.init(rawValue:))",
        "RiskLevel?.none",
    ),
    Mutant("risknotwritten", T, "context[Key.risk] = risk.map { Data($0.rawValue.utf8) }", "", mode="stmt"),
    Mutant("riskkey", T, "\"risk\"", "\"level\""),
    Mutant("risknotkept", O, "state.withLock { $0.risk.record(assessments) }", "", mode="stmt"),
    Mutant("absentkindkept", O, "Set(last.keys).union(assessments.byKind.keys)", "Set(assessments.byKind.keys)"),
    Mutant("onlymigrainerecorded", O, "Set(last.keys).union(assessments.byKind.keys)", "Set(last.keys).union([PainKind.migraine.category])"),
    Mutant("unavailableclears", O, "assessment != .unavailable", "true"),
    Mutant("lastlevelforgotten", O, "last[kind] = assessment.level", "", mode="stmt"),
    Mutant("mainkindignored", O, "sent.level(of: mainKind.category)", "sent.level(of: PainKind.migraine.category)"),
    # The report kept for the complications: in memory.
    Mutant("reportnotheld", E, "kept = report", "", mode="stmt"),
    Mutant("reportreadnone", E, "await self.kept", "PressureReport?.none"),
    Mutant("reportstorenotcached", E, ".cached", "Scope.unique as Scope"),
    # In the shared Keychain group.
    Mutant("reportnotsetinkeychain", H, "try keychain.set(bytes, account: account)", "", mode="stmt"),
    Mutant("reportreadasnone", H, "return try PressureReport(applicationContext: context)", "return nil", mode="stmt"),
    Mutant("missingitemthrows", H, "return nil", "throw PressureReportStoreError.cannotRead", mode="stmt", nth=0),
    Mutant("reportsaveerror", H, "throw .cannotSave", "throw PressureReportStoreError.cannotRead", mode="stmt"),
    Mutant("reportreaderror", H, "throw .cannotRead", "throw PressureReportStoreError.cannotSave", mode="stmt"),
    Mutant("reportaccountrenamed", H, '"pressureReport"', '"report"'),
    # The shared Keychain seam's dictionaries and the group's name.
    Mutant("sharedservicerenamed", Y, '"WatchTransfer"', '"WatchTransferShared"', nth=1),
    Mutant("sharedgrouprenamed", Y, '"io.github.tyler-keith-thompson.migrainetracker.shared"', '"io.github.tyler-keith-thompson.migrainetracker"'),
    Mutant("sharedgroupunprefixed", Y, '"\\(prefix).\\(sharedGroupIdentifier)"', "sharedGroupIdentifier"),
    Mutant("sharedgroupomitted", Y, "kSecAttrAccessGroup", "kSecAttrLabel", nth=1),
    Mutant("sharedwhenunlocked", Y, "kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly", "kSecAttrAccessibleWhenUnlockedThisDeviceOnly", nth=0),
    Mutant("sharedbackedup", Y, "kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly", "kSecAttrAccessibleAfterFirstUnlock", nth=0),
    Mutant("probewhenunlocked", Y, "kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly", "kSecAttrAccessibleWhenUnlocked", nth=1),
    Mutant("sharedsynced", Y, "false", "true", nth=0),
    Mutant("probesynced", Y, "false", "true", nth=1),
    Mutant("sharedfilekeychain", Y, "kSecUseDataProtectionKeychain", "kSecAttrIsInvisible", nth=0),
    Mutant("readmatchesall", Y, "kSecMatchLimitOne", "kSecMatchLimitAll", nth=0),
    Mutant("readreturnsnodata", Y, "kSecReturnData", "kSecReturnRef"),
    Mutant("probefindsnoattributes", Y, "kSecReturnAttributes", "kSecReturnRef", nth=0),
    Mutant("probeaddsnoattributes", Y, "kSecReturnAttributes", "kSecReturnRef", nth=1),
    Mutant("probeaccountrenamed", Y, '"accessGroupProbe"', '"pressureReport"'),
    Mutant("additionwithoutdata", Y,
           "item(account: account, accessGroup: accessGroup).merging(update(to: data)) { $1 }",
           "item(account: account, accessGroup: accessGroup)"),
    Mutant("prefixatstart", Y, "dot != group.startIndex", "true"),
    Mutant("prefixwithdot", Y, "group[..<dot]", "group[...dot]"),
    Mutant("prefixlastdot", Y, 'group.firstIndex(of: ".")', 'group.lastIndex(of: ".")'),
    Mutant("lockedstatusasfailure", Z, "self = .interactionNotAllowed", "self = .failure", mode="stmt"),
    Mutant("entitlementstatusasfailure", Z, "self = .missingEntitlement", "self = .failure", mode="stmt"),
    Mutant("otherstatusasentitlement", Z, "self = .failure", "self = .missingEntitlement", mode="stmt", nth=2),
    # The keeper.
    Mutant("reportnotkeptforfaces", F, "try await store.keep(report).execute()", "", mode="stmt"),
    Mutant("facesnotreloaded", F, "timelines.reloadAllTimelines()", "", mode="stmt"),
    Mutant("reloadbeforekeep", F,
           "try await store.keep(report).execute()",
           "timelines.reloadAllTimelines()\n                try await store.keep(report).execute()",
           mode="stmt"),
    # The first "return" is in a doc comment.
    Mutant("reloadaftercancel", F, "return", "", mode="stmt", nth=1),
    Mutant("reloadafterfailure", F, "continue", "", mode="stmt"),
    Mutant("riskssentwithout", O, "sent.level(of: mainKind.category)", "RiskLevel?.none"),

    # The kind travels with each migraine; one without reads as a migraine. Sorting the kind's keys
    # isn't planted: without it the bytes may still come out sorted, so no test pins it reliably.
    Mutant("kindnotread", U, "kind = decoded", "kind = .migraine", mode="stmt"),
    Mutant("nokindasheadache", U, "kind = .migraine", "kind = .headache", mode="stmt", nth=1),
    Mutant("unreadablekindasmigraine", U, "try? JSONDecoder().decode(PainKind.self, from: bytes)", "Optional(PainKind.migraine)"),
    Mutant("kindnotsent", U, "userInfo[UserInfoKey.kind] = try? JSONEncoder.sortingKeys.encode(kind)", "", mode="stmt"),
    Mutant("senderkindignored", S, "MigraineEntry(start: wallClock.now, kind: kind)", "MigraineEntry(start: wallClock.now)"),
    Mutant("senderfailedentrylost", S, "return .failed(entry)", "return .failed(MigraineEntry(start: entry.start))", mode="stmt"),
    Mutant("senderremovedentrylost", S, "return .removed(entry)", "return .removed(MigraineEntry(start: entry.start))", mode="stmt", nth=0),
    Mutant("sendernotremovedentrylost", S, "return .notRemoved(entry)", "return .notRemoved(MigraineEntry(start: entry.start))", mode="stmt", nth=1),
    # The main kind rides in the report.
    Mutant("mainkindnotread", T, "context[Key.mainKind].flatMap { try? JSONDecoder().decode(PainKind.self, from: $0) } ?? .migraine", ".migraine"),
    Mutant("mainkindnotsent", T, "context[Key.mainKind] = try? encoder.encode(mainKind)", "", mode="stmt"),
    Mutant("mainkindnotkept", T, "self.mainKind = mainKind", "self.mainKind = .migraine", mode="stmt"),
    Mutant("reportmainkindignored", O, "kindPreference.kind", ".migraine", nth=1),
    Mutant("mainkindpicksignored", O, "kindPreference.kindUpdates()", "AsyncStream<PainKind> { $0.finish() }"),
    # The newest hour's estimate passed over once a reading supersedes it (MT-68).
    Mutant("supersedednotremoved", T, "readings.removingSuperseded()", "Array(readings)"),
    # The watch's readings join the iPhone's series, so a batch marks each the iPhone's both ways.
    Mutant("sentasipad", "PressureReadingBatch.swift", ".iPhone", "DeviceFamily.iPad", nth=0),
    # The mutant before this one wraps the first `.iPhone`; the received reading's is the second.
    Mutant("receivedasipad", "PressureReadingBatch.swift", ".iPhone", "DeviceFamily.iPad", nth=1),

    # A migraine the person logged by answering a question on the watch (keep(_:)): kept in the
    # watch's log, which keeps it once, and sent.
    Mutant("keepnotappended", S, "try await migraineLog.append(entry).execute()", "", mode="stmt", nth=0),
    Mutant("keepnotsent", S, "await sender.send(entry)", "", mode="stmt"),

    # An answer to a question as it travels to the iPhone.
    Mutant("answerkeyrenamed", AU, '"riskQuestionAnswer"', '"answer"'),

    # The watch's side of an answer: a Yes as the question's entry through the migraine sender, a
    # No to the iPhone.
    Mutant("answeryesrandomid", AS, "answer.question.entryIdentifier", "UUID()"),
    Mutant("answeryesatanswer", AS, "answer.entryStart", "answer.answeredAt"),
    Mutant("answeryesasmigraine", AS, "answer.question.kind.kind", "PainKind.migraine"),
    Mutant("answernonotsent", AS, "            return DeferredTask { try await session.transferUserInfo(try answer.userInfo()).execute() }", "            return DeferredTask {}", mode="stmt"),

    # The iPhone's inbox hands an answer to the answer handler.
    Mutant("inboxanswersasmigraines", N, "RiskQuestionAnswer.isAnswer(userInfo)", "false"),
    Mutant("inboxanswernothandled", N, "try await answers.handle(answer).execute()", "", mode="stmt"),

    # No watch to send a report to is told apart from a refused context, and the report is tried
    # again (MT-115).
    Mutant("notpairedcode", J, "7005", "7004"),
    Mutant("notinstalledcode", J, "7006", "7007"),
    Mutant("refusaldomain", J, '"WCErrorDomain"', '"NSCocoaErrorDomain"'),
    Mutant("refusalanydomain", J, "error.domain", "Self.watchConnectivityDomain"),
    # Each case's code alone, as an expression pattern takes the switch; the second mutates the second
    # occurrence, as notpairedunsorted's new text holds the code too.
    Mutant("notpairedunsorted", J, "Self.deviceNotPairedCode", "Self.watchAppNotInstalledCode"),
    Mutant("notinstalledunsorted", J, "Self.watchAppNotInstalledCode", "Self.deviceNotPairedCode", nth=1),
    Mutant("nowatchasrefusal", J, "self = .counterpartUnavailable", "self = .contextNotUpdated", mode="stmt"),
    # The second: nowatchasrefusal, before it, writes the same statement into its if.
    Mutant("refusalasnowatch", J, "self = .contextNotUpdated", "self = .counterpartUnavailable", mode="stmt", nth=1),
    Mutant("nowatchsentrecorded", O, "try await session.updateApplicationContext(stamped.applicationContext).execute()", "try? await session.updateApplicationContext(stamped.applicationContext).execute()"),
    # The hours of movement as they travel, and their way in.
    Mutant("hourskeyasreadings", MB, "\"movementHours\"", "\"barometerReadings\""),
    Mutant("hourshortaccepted", MB, "data.count.isMultiple(of: Self.hourByteCount)", "true"),
    Mutant("hoursoffaccepted", MB, "MovementHour.start(holding: start) == start", "true"),
    Mutant("hourssecondsunbounded", MB, "(1 ... 3_600).contains(recordedSeconds)", "true"),
    Mutant("hoursmovementbelownone", MB, "numbers[2] >= 0", "true"),
    Mutant("hoursstillunbounded", MB, "(0 ... 60).contains(stillMinutes)", "true"),
    Mutant("hoursanywornmark", MB, "numbers[4] == 0 || numbers[4] == 1", "true"),
    Mutant("hoursworninverted", MB, "isWorn ? 1 : 0", "isWorn ? 0 : 1"),
    Mutant("inboxmovementasmigraine", N, "MovementHourBatch.isBatch(userInfo)", "false"),
    Mutant("inboxmovementdropped", N, "await movements.receive(try MovementHourBatch(userInfo: userInfo))", "_ = try MovementHourBatch(userInfo: userInfo)", mode="stmt"),
    Mutant("movementnotkept", MV, "try await store.keep(batch.hours.map { ReceivedMovementHour(hour: $0, receivedAt: now) }).execute()", "", mode="stmt"),
    Mutant("arrivalasthehours", MV, "ReceivedMovementHour(hour: $0, receivedAt: now)", "ReceivedMovementHour(hour: $0, receivedAt: $0.start)"),
    # The recorder: when it records, which hours it takes, and the bookmark.
    Mutant("bookmarknotread", BM, "(defaults.object(forKey: Self.key) as? Double).map(Date.init(timeIntervalSince1970:))", "Date?.none"),
    Mutant("movementunavailable", MR, "sensor.isAvailable", "true"),
    Mutant("movementrefused", MR, "sensor.authorizationStatus.allowsRecording", "true"),
    Mutant("notrecording", MR, "sensor.startRecording(for: Self.recordingDuration)", "", mode="stmt"),
    Mutant("recordingshorter", MR, "12 * 60 * 60", "11 * 60 * 60"),
    Mutant("readtoolate", MR, "hour.addingTimeInterval(MovementHour.duration + _MovementRecorder.recordingDelay) <= now",
           "hour.addingTimeInterval(MovementHour.duration + _MovementRecorder.recordingDelay) < now"),
    Mutant("readtoosoon", MR, "MovementHour.duration + _MovementRecorder.recordingDelay", "MovementHour.duration", nth=1),
    Mutant("readoldhours", MR, "3 * 24 * 60 * 60", "4 * 24 * 60 * 60"),
    Mutant("readparthour", MR, "start == date ? start : start.addingTimeInterval(MovementHour.duration)", "start"),
    Mutant("skipwholehour", MR, "start == date ? start : start.addingTimeInterval(MovementHour.duration)", "start.addingTimeInterval(MovementHour.duration)"),
    Mutant("futurebookmarkkept", MR, "kept <= hourOfNow", "true"),
    Mutant("firstlaunchnobookmark", MR, "bookmark.move(to: hourOfNow)", "", mode="stmt"),
    Mutant("expiryunheard", MR, "work.cancel()", "", mode="stmt", nth=0),
    Mutant("cancellationunheard", MR, "work.cancel()", "", mode="stmt", nth=1),
    Mutant("systemstimenotheld", MR, "ended.wait()", "", mode="stmt"),
    # The reader: five minutes at a time, each slice once, none after a cancellation, and none again.
    Mutant("slicestartover", RE, "self.reading = reading", "", mode="stmt"),
    Mutant("anotherhoursreading", RE, "kept.accumulator.start == start", "true"),
    Mutant("cancelledreadson", RE, "try Task.checkCancellation()", "", mode="stmt"),
    Mutant("cancelledslicelost", RE, "try await Task { try await samples.execute() }.value", "try await samples.execute()"),
    Mutant("tenminuteslices", RE, "5 * 60", "10 * 60"),
    Mutant("hournotsent", MR, "try await session.transferUserInfo(MovementHourBatch(hours: [movement]).userInfo).execute()", "", mode="stmt"),
    Mutant("failedtransferpassedover", MR, "try await session.transferUserInfo(MovementHourBatch(hours: [movement]).userInfo).execute()", "try? await session.transferUserInfo(MovementHourBatch(hours: [movement]).userInfo).execute()", mode="stmt"),
    Mutant("bookmarkstays", MR, "bookmark.move(to: hour)", "", mode="stmt", nth=0),
    Mutant("passestogether", MR, "try await passes.enqueue { try await work.execute() }", "try await work.execute()", mode="stmt"),

    # When the report was sent, which the watch tells reports apart by (MT-159).
    Mutant("sentatnotwritten", T, "context[Key.sentAt] = sentAt?.timeIntervalSinceReferenceDate.bigEndianBytes", "", mode="stmt"),
    Mutant("sentatnotread", T, "sentAt = Date(timeIntervalSinceReferenceDate: seconds)", "sentAt = nil", mode="stmt"),
    # The third: reportbadchangeignored writes a second ahead of it.
    Mutant("sentatbadignored", T, "Double(bigEndianBytes: bytes)", "Optional(Double(bigEndianBytes: bytes) ?? 0)", nth=2),
    Mutant("isreportalways", T, "userInfo[Key.pressure] != nil", "true"),
    Mutant("olderreporttaken", Q, "sent < last", "false"),
    Mutant("sametimedropped", Q, "sent < last", "(sent <= last)", nth=0),
    Mutant("samereporttwice", Q, "guard report != held else { return }", "", mode="stmt"),
    Mutant("reporttofacedropped", S, "reports.receive(userInfo)", "", mode="stmt"),
    Mutant("allreceipts", S, "PressureReport.isReport(userInfo)", "false"),

    # What changes the complications.
    Mutant("nofaceunchanged", PC, "return true", "return false", mode="stmt", nth=0),
    Mutant("facetrendignored", PC, "first.trend == second.trend", "true"),
    Mutant("faceriskignored", PC, "first.risk == second.risk", "true"),
    Mutant("facekindignored", PC, "first.riskKindName == second.riskKindName", "true"),
    Mutant("facekindwithoutrisk", PC, "report.risk == nil", "false"),
    Mutant("facechangeignored", PC, "first.change?.value == second.change?.value", "true"),
    Mutant("faceunitignored", PC, "first.change?.unit == second.change?.unit", "true"),
    Mutant("facechangeunrounded", PC, "report.threeHourChange.map(report.unit.roundedChange)", "report.threeHourChange"),
    Mutant("facestaleatthree", PC, "now.timeIntervalSince(shown.timestamp) > Self.staleAge", "now.timeIntervalSince(shown.timestamp) >= Self.staleAge"),
    Mutant("facestalesameweather", PC, "timestamp > shown.timestamp", "true"),
    Mutant("facestalesooner", PC, "3 * 60 * 60", "2 * 60 * 60"),

    # What the iPhone pushes to the face, and one report at a time.
    Mutant("facepushedbeforerisks", O, "sent.hasRisks", "true"),
    Mutant("facepushedalways", O, "stamped.changesComplications(showing: sent.face, at: now)", "true"),
    Mutant("facenobudget", O, "try await session.remainingComplicationTransfers().execute() > 0", "true"),
    Mutant("facenotpushed", O, "try await session.transferCurrentComplicationUserInfo(stamped.applicationContext).execute()", "", mode="stmt"),
    Mutant("facenotremembered", O, "sent.recordFace(report)", "", mode="stmt"),
    Mutant("facenotseeded", O, "$0.face = .shows(report)", "$0.face = .shows(nil)", mode="stmt", nth=0),
    Mutant("reportsovertake", O, "sender.reports.enqueueWithoutWaiting { await work.finish(result) }", "Task { await work.finish(result) }", mode="stmt"),
    # A caller cancelled before its report's turn waits for it all the same.
    Mutant("cancelledwaitsitsturn", O, "try await result.execute()", "try await Task { try await result.execute() }.value"),
    Mutant("sendercancelunheard", O, "work.cancel()", "", mode="stmt"),
    Mutant("backgroundrisksdropped", O, "sender.sent.record(try await assessment.execute())", "_ = try await assessment.execute()", mode="stmt"),
    Mutant("backgroundnotsent", O, "_ = try await sender.newestReport().execute()", "", mode="stmt"),
    Mutant("reportsendernotcached", O, ".cached", "Scope.unique as Scope"),
    # The level the last launch sent, until this one has the kind's risk.
    Mutant("lastlaunchlevelforgotten", O, "$0.risk.lastLaunch = report", "", mode="stmt"),
    Mutant("lastlaunchanykind", O, "lastLaunch?.mainKind.category == kind", "true"),
    Mutant("lastlaunchovernone", O, "return recorded", "if recorded != nil { return recorded }", mode="stmt"),
    Mutant("lastlaunchoverabsent", O, "!assessed.contains(kind)", "false"),
    Mutant("lastlaunchunreadsends", O, "guard knowsLastLaunch else { return stamped }", "", mode="stmt"),
    Mutant("lastlaunchalwaysread", O, "guard !sent.knowsLastLaunch else { return }", "", mode="stmt"),

    # The watch's asking and the iPhone's answer.
    Mutant("requestalways", PR, "message[key] != nil", "true"),
    Mutant("requestlimitshort", RQ, "Duration.seconds(15)", "Duration.seconds(14)"),
    Mutant("answerdropped", RQ, "receiver.receive(answer)", "", mode="stmt"),
    Mutant("answeranything", RS, "PressureReportRequest.isRequest(message.contents)", "true"),
    Mutant("answernofill", RS, "await run(fill(), until: fillWait)", "", mode="stmt"),
    Mutant("answeralwaysfills", RS, "await !holdsNewestWeather()", "true"),
    Mutant("freshanysource", RS, "$0.source == .weather", "true"),
    Mutant("freshonlyretrieved", RS, "$0.source == .weather", "($0.source == .weather && $0.retrievedAt != nil)"),
    Mutant("freshanyhour", RS, "DateInterval(start: hour, end: now)", "DateInterval(start: hour.addingTimeInterval(-3_600), end: now)"),
    Mutant("filllimitshort", RS, "Duration.seconds(10)", "Duration.seconds(9)"),
    Mutant("answertimenotheld", RS, "answering.wait()", "", mode="stmt"),
    Mutant("answertimeneverleft", RS, "answering.leave()", "", mode="stmt"),
    Mutant("expiryfillwaited", RS, "try? fillWait.send()", "", mode="stmt"),
    Mutant("expiryunanswered", RS, "try? expired.send()", "", mode="stmt"),
    Mutant("expiredlimitshort", RS, "Duration.seconds(1)", "Duration.milliseconds(999)"),
    Mutant("answerempty", RS, "report?.applicationContext ?? [:]", "[String: Data]()"),
    Mutant("answertwice", WM, "answer = nil", "", mode="stmt"),
    Mutant("releasedunanswered", WM, "reply([:])", "", mode="stmt"),

    # The watch's time in the background.
    Mutant("backgroundnotpending", WB, "!isPending", "true"),
    Mutant("backgroundnothandled", WB, "try await session.deliveriesHandled().execute()", "", mode="stmt"),
    Mutant("backgroundnotkept", WB, "await keeper.waitUntilNewestKept()", "", mode="stmt"),
    Mutant("keepernewestany", F, "report == receiver.newestReport", "true"),
    Mutant("reportkeepernotcached", F, ".cached", "Scope.unique as Scope"),
    Mutant("deliveriesnewestonly", DQ, ".unbounded", "AsyncStream<Delivery>.Continuation.BufferingPolicy.bufferingNewest(1)"),
    Mutant("deliveriesallkept", DQ, ".bufferingNewest(1)", "AsyncStream<Delivery>.Continuation.BufferingPolicy.unbounded", nth=1),
    Mutant("deliveryhandledatonce", DQ, "number >= newest", "true"),
    Mutant("deliveryneverhandled", DQ, "handledNumber.send(given.load(ordering: .relaxed))", "", mode="stmt"),
    Mutant("notreachablecode", MF, "7007", "7008"),
    Mutant("failureanydomain", MF, "error.domain == Self.watchConnectivityDomain", "true"),

    # The stand-in's later calls, in the order they stand in the file, after the three above.
    Mutant("standincontext", X, "throw WatchSessionError.unsupported", "return [:]", mode="stmt", nth=5),
    Mutant("standinbudget", X, "throw WatchSessionError.unsupported", "return 0", mode="stmt", nth=6),
    Mutant("standinpushes", X, "throw WatchSessionError.unsupported", "", mode="stmt", nth=7),
    Mutant("standinmessages", X, "throw WatchSessionError.unsupported", "return [:]", mode="stmt", nth=8),

    # The entries logged on the watch lately, from the screen, the Smart Stack or by Siri.
    Mutant("recentnotadded", EN, "log.entries.append(entry)", None, mode="stmt"),
    Mutant("recentaddedtwice", EN, "!log.holds(entry)", "true"),
    Mutant("recentnotremoved", EN, "log.entries.removeAll { $0.id == entry.id }", None, mode="stmt"),
    Mutant("recentneverdropped", EN, "entries.removeAll { $0.isOld(at: now) }", None, mode="stmt"),
    Mutant("recentdroppedattwohours", EN, "abs(now.timeIntervalSince(start)) > Self.repeatWindow",
           "abs(now.timeIntervalSince(start)) >= Self.repeatWindow"),
    Mutant("recentnotshared", EN, "Factory(scope: .cached) { RecentEntries() }", "Factory { RecentEntries() }"),
    Mutant("unsavednotkept", EN, "log.unsaved = entry", None, mode="stmt"),
    Mutant("unsavedclearedbyanykind", EN, "log.unsaved?.kind == entry.kind", "true"),
    Mutant("unsavedneverdropped", EN, "unsaved?.isOld(at: now) == true", "false"),
    Mutant("restoreddoubles", EN, "!log.holds($0)", "true"),
    Mutant("restoredkeepsold", EN, "log.dropOld(at: now)", None, mode="stmt", nth=1),
    Mutant("restoredfailurewins", EN, "log.unsaved ?? kept.unsaved", "kept.unsaved ?? log.unsaved"),
    Mutant("recentanykind", RL, "$0.isProbablyRepeated(by: kind, at: now)", "true"),
    Mutant("recentoldest", RL, "$0.start < $1.start", "$0.start > $1.start"),
    Mutant("unsavedanykind", RL, "unsaved?.isProbablyRepeated(by: kind, at: now) ?? false", "unsaved != nil"),
    # Kept for the Smart Stack's log button and the next launch.
    Mutant("recentnotrestored", RK, "recentEntries.restore(kept, at: clock.now)", None, mode="stmt"),
    Mutant("recentkeptunchanged", RK, "log != kept", "true"),
    Mutant("recentfailurereloads", RK, "return false", None, mode="stmt"),
    Mutant("recentnotreloaded", RK, "timelines.reloadAllTimelines()", None, mode="stmt"),
    Mutant("recentnewestany", RK, "log == recentEntries.log", "true"),
    Mutant("recentkeepernotcached", RK, "Factory(scope: .cached) { _RecentLogKeeper() as RecentLogKeeper }",
           "Factory { _RecentLogKeeper() as RecentLogKeeper }"),
    Mutant("recentstorenotcached", "RecentLogStore.swift", "Factory(scope: .cached) { _RecentLogStore() as RecentLogStore }",
           "Factory { _RecentLogStore() as RecentLogStore }"),
    Mutant("recentunsavednotwritten", "KeychainRecentLogStore.swift", "log.unsaved?.userInfo", "nil"),
    # The save heard of before the session takes the entry.
    Mutant("keepsendlimitshort", S, "Duration.seconds(2)", "Duration.milliseconds(1_999)"),
]
