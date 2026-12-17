# Planted bugs for WatchTransfer; run with `just mutate WatchTransfer`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/WatchTransfer/<file>
# (or `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression.
# Every mutant must be caught; one that survives needs a test, or a note here saying why it is
# equivalent to the original.
#
# Known equivalent mutants (they survive by design): none planted.
#
# Not planted: the WatchConnectivity branch of _WatchSession.swift (activation, the delegate's
# callbacks, the transfer itself, the failed transfers it passes on). Only a paired iPhone and watch
# reach it, and no test runs on them; the stand-in the Mac builds is planted below, and the gate the
# branch waits on (ActivationGate.swift), which is apart from it so the Mac reaches it.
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
# Not planted: the logging in each catch, which tests don't pin.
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
G = "ActivationGate.swift"
W = "WatchLogState.swift"
X = "_WatchSession.swift"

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
    Mutant("receivernotactivating", R, "session.activate()", "", mode="stmt"),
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
    Mutant("previousnotsent", S, "Task { await sender.send(previous) }", "", mode="stmt"),
    Mutant("loggednottapsent", S, "return entry", "return nil", mode="stmt", nth=0),
    Mutant("keptnottapsent", S, "return entry", "return nil", mode="stmt", nth=1),
    Mutant("tapstartwrong", S, ".saving(MigraineEntry(start: wallClock.now))", ".saving(MigraineEntry(start: Date(timeIntervalSince1970: 0)))"),
    Mutant("undowaitshort", S, "WatchLogState.undoTime", "Duration.seconds(9)"),
    Mutant("cancelledwaitkeeps", S,
           "// Cancelled: Undo was tapped, the button logged another, or the screen went away.\n                return nil",
           "return .kept(entry)",
           mode="stmt"),
    Mutant("keptnotsent", S, "await send(entry)", "", mode="stmt", nth=0),
    Mutant("unsentnotsent", S, "await send(entry)", "", mode="stmt", nth=1),
    Mutant("savenotappended", S, "try await migraineLog.append(entry).execute()", "", mode="stmt"),
    Mutant("savefailurelogged", S, "return .failed", "return .logged(entry)", mode="stmt"),
    Mutant("removenotremoving", S, "try await migraineLog.remove(entry).execute()", "", mode="stmt", nth=0),
    Mutant("notfoundnotremoved", S, "return .removed", "return .notRemoved", mode="stmt", nth=1),
    # The mutant before this one writes a `return .notRemoved` ahead of the catch-all's.
    Mutant("removefailureremoved", S, "return .notRemoved", "return .removed", mode="stmt", nth=1),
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

    # The state.
    Mutant("undotimeshort", W, "Duration.seconds(10)", "Duration.seconds(9)"),
    Mutant("exchangealways", W, "self == expected", "true"),

    # The gate every transfer waits on.
    Mutant("gatepassesactivating", G, "continue", "return", mode="stmt"),
    Mutant("gateignoresfailure", G, "throw error", "return", mode="stmt"),
    Mutant("gatenotmoved", G, "states.send(state)", "", mode="stmt"),

    # The stand-in session where WatchConnectivity doesn't exist.
    Mutant("standinsends", X, "throw WatchSessionError.unsupported", "", mode="stmt", nth=0),
    Mutant("standinoutstanding", X, "throw WatchSessionError.unsupported", "return []", mode="stmt", nth=1),
]
