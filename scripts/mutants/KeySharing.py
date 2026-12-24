# Planted bugs for KeySharing; run with `just mutate KeySharing`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/KeySharing/<file>
# (or `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression.
# Every mutant must be caught; one that survives needs a test, or a note here saying why it is
# equivalent to the original.
#
# Known equivalent mutants (they survive by design): none.
#
# Not planted: _KeySharingDatabase.swift, the adapter over CKContainer and CKDatabase. CloudKit
# refuses a process without the app's iCloud entitlement, which no test bundle has, so no test can
# call it; what it decides itself (how a CKError reads, how records are laid out) is in
# KeySharingError+CloudKit.swift and KeyRecords+CloudKit.swift, planted below.
#
# Not planted: the purpose the pass makes its key for (`.background`). The pass makes a key only
# once it has opened the creation gate itself, so either purpose is admitted alike.
#
# Not planted: the log line's stage names, and the bound's own comment; tests don't pin logs.
#
# Not planted: the guard that skips an envelope of a key the device holds already. Without it the
# pass opens that envelope again and keeps the key again, which keeping refuses quietly, and the
# keyring holds each key once: nothing a caller sees changes, only the work.
#
# Not planted: the `break` past a device whose key isn't an X-Wing key, as `continue`. Every key
# then fails to seal to it the same way, so the envelopes made are the same.
#
# Not planted: the record type checks in KeyRecords+CloudKit.swift. A record of the other type
# lacks the fields read, so it throws failure either way; the checks keep a later record type with
# the same field names from reading as one of these.
#
# Not planted: DeviceKind's iPad and Mac-app branches. The tests run on the Mac and in an iPhone
# simulator, where neither is taken.
#
# KeySharing.pins.json beside this file names the tests that caught each mutant; `just mutate`
# writes it, and it is committed. LIMIT, when set, is how many seconds a bundle may run under a
# mutant before it counts as caught (120 by default).

TESTS = ["KeySharingTests"]

P = "KeySharingPass.swift"
D = "DeviceRecord.swift"
W = "WrappedKeyRecord.swift"
E = "KeySharingError+CloudKit.swift"
C = "KeyRecords+CloudKit.swift"
K = "DeviceKind.swift"
S = "DataKeySharing.swift"

X = "CloudKitErrorDescription.swift"

MUTANTS = [
    # The pass. `creationGate.open()` occurs for no account, for a failure before the zone was read,
    # then once the zone was read; each mutant leaves the text of the others as it was.
    Mutant("noaccountgateheld", P, "creationGate.open()", "", mode="stmt", nth=0),
    Mutant("failuregateheld", P, "creationGate.open()", "", mode="stmt", nth=1),
    Mutant("foundgateheld", P, "creationGate.open()", "", mode="stmt", nth=2),
    Mutant("noaccountshared", P, "return .localOnly", "return .shared", mode="stmt"),
    Mutant("awaitingnever", P, "held.isEmpty && !(found?.wrappedKeys.isEmpty ?? true)", "false"),
    Mutant("zonenotmade", P, "try await cloud { try await database.createZone().execute() }", "", mode="stmt"),
    Mutant("firstdevicemakesnokey", P, "held.isEmpty ? [try makeKey()] : held", "held"),
    Mutant("firstdevicewrapsnothing", P, "wrapped(keys, for: [thisDevice], besides: [])", "[]"),
    Mutant("othersenvelopesopened", P, "wrappedKey.device == thisDevice.identifier", "true"),
    Mutant("receivedkeynotkept", P, "try keep(key)", "", mode="stmt"),
    # `throw .envelopeRejected` occurs at the end of the pass first, then in unwrapped(_:) twice; the
    # mutants that write one more come after those that count them.
    Mutant("rejectionswallowed", P, "throw .envelopeRejected", "", mode="stmt", nth=0),
    Mutant("cannotunwrapnotrejected", P, "throw .envelopeRejected", "throw .dataKeyUnavailable", mode="stmt", nth=1),
    Mutant("keyunchecked", P, "guard key.identifier == wrappedKey.keyIdentifier else { throw .envelopeRejected }", "", mode="stmt"),
    Mutant("rejectionstopspass", P, "rejected = true", "throw .envelopeRejected", mode="stmt"),
    Mutant("emptyzonenokey", P, "keys = [try makeKey()]", "", mode="stmt"),
    Mutant("emptyzoneignored", P, "found.wrappedKeys.isEmpty", "false"),
    Mutant("neverpublished", P, "found.devices.contains { $0.identifier == thisDevice.identifier }", "true"),
    Mutant("alwayspublished", P, "found.devices.contains { $0.identifier == thisDevice.identifier }", "false"),
    Mutant("missingnotsaved", P, "!published || !missing.isEmpty", "!published"),
    Mutant("alwayssaved", P, "!published || !missing.isEmpty", "true"),
    Mutant("awaitingasshared", P, "keys.isEmpty ? .awaitingKey : .shared", ".shared"),
    Mutant("misnamedwrapped", P, "device.isNamedAfterItsKey", "true"),
    Mutant("existingwrappedagain", P, "!held.contains([Data(device.identifier.utf8), key.identifier])", "true"),
    # `throw .dataKeyUnavailable` first occurs where the device's public key can't be had, then in
    # heldKeys(); the mutants before these write theirs after both, and the one after writes one in
    # heldKeys().
    Mutant("publickeyfailureignored", P, "throw .dataKeyUnavailable", "throw .failure", mode="stmt", nth=0),
    Mutant("lockedasnokey", P, "throw .dataKeyUnavailable", "return []", mode="stmt", nth=1),
    Mutant("nokeyasfailure", P, "return []", "throw .dataKeyUnavailable", mode="stmt", nth=0),
    Mutant("racedkeynotread", P, "return try dataKeyStore.dataKey()", "throw KeySharingError.dataKeyUnavailable", mode="stmt"),
    Mutant("clouderrorasfailure", P, "throw KeySharingError(error)", "throw .failure", mode="stmt"),
    # A pass cancelled before the zone answered leaves the gate as it was.
    Mutant("cancelopensgate", P, "throw .cancelled", "creationGate.open()\nthrow .cancelled", mode="stmt"),

    # Running a pass: one at a time through the queue, bounded, and cancelled from the caller.
    Mutant(
        "notqueued", S,
        "try await passes.enqueue {\n                        try await Self.timing.measure(\"Sharing the data keys\") { try await bounded.execute() }\n                    }",
        "try await { _ = passes; return try await bounded.execute() }()",
        mode="stmt",
    ),
    Mutant("cancelnotforwarded", S, "bounded.cancel()", "", mode="stmt"),
    Mutant("boundshort", S, "Duration.seconds(15)", "Duration.seconds(14)"),
    Mutant("boundlong", S, "Duration.seconds(15)", "Duration.seconds(16)"),
    Mutant("timeoutasfailure", S, "KeySharingError.timedOut", "KeySharingError.failure"),
    Mutant("cancellationkeptascancelled", S, "throw CancellationError()", "throw KeySharingError.cancelled", mode="stmt"),

    # The device's record and the envelope's.
    Mutant("identifierlong", D, "SHA256.hash(data: publicKey).prefix(16)", "SHA256.hash(data: publicKey).prefix(32)"),
    Mutant("identifieruppercase", D, '"%02x"', '"%02X"'),
    Mutant("namecheckalways", D, "identifier == Self.identifier(of: publicKey)", "true"),
    Mutant("kindnamedwrong", D, "kind.rawValue", '"iPhone"'),
    Mutant("namewithoutdot", W, '"."', '""'),
    Mutant("keyhexuppercase", W, '"%02x"', '"%02X"'),
    Mutant("boundwithoutdevice", W, "Data(device.utf8) + keyIdentifier", "keyIdentifier"),
    Mutant("boundwithoutkey", W, "Data(device.utf8) + keyIdentifier", "Data(device.utf8)"),

    # What a CKError means.
    Mutant("keysharingerrorasfailure", E, "self = error", "self = .failure", mode="stmt"),
    Mutant("networkasfailure", E, "self = .networkFailure", "self = .failure", mode="stmt"),
    Mutant("quotaasfailure", E, "self = .quotaExceeded", "self = .failure", mode="stmt"),
    Mutant("notauthenticatedasfailure", E, "self = .notAuthenticated", "self = .failure", mode="stmt"),
    Mutant("zonemissingasfailure", E, "self = .zoneMissing", "self = .failure", mode="stmt"),
    Mutant("batchfailurefirst", E, "($0 as? CKError)?.code != .batchRequestFailed", "true"),
    # `self = .cancelled` in order: a CancellationError's, then CloudKit's operationCancelled.
    Mutant("cancellationasfailure", E, "self = .cancelled", "self = .failure", mode="stmt", nth=0),
    Mutant("cloudkitcancelasfailure", E, "self = .cancelled", "self = .failure", mode="stmt", nth=1),
    Mutant("partialasfailure", E, "Self.mostTelling(Array((error.partialErrorsByItemID ?? [:]).values)) ?? .failure", "KeySharingError.failure"),

    # How records are laid out: each field read under another name than it is written.
    Mutant("devicetypenamed", C, '"Device"', '"Devices"'),
    Mutant("envelopetypenamed", C, '"WrappedKey"', '"WrappedKeys"'),
    Mutant("publickeyfield", C, '"publicKey"', '"publicKeys"', nth=0),
    Mutant("kindfield", C, '"kind"', '"kinds"', nth=0),
    Mutant("firstseenfield", C, '"firstSeen"', '"firstSeens"', nth=0),
    Mutant("devicefield", C, '"device"', '"devices"', nth=0),
    Mutant("keyidentifierfield", C, '"keyIdentifier"', '"keyIdentifiers"', nth=0),
    Mutant("envelopefield", C, '"envelope"', '"envelopes"', nth=0),

    # The kind a Mac names: the first `.mac`, the macOS branch.
    Mutant("macasiphone", K, ".mac", "DeviceKind.iPhone", nth=0),

    # What a log line says of a CloudKit error (CloudKitErrorDescription.swift, the same file in
    # CloudSync): codes, names and counts.
    Mutant("partialitemsdropped", X, "error.code == .partialFailure", "false"),
    Mutant("emptyitemslisted", X, "!items.isEmpty", "true"),
    Mutant("morecodeslisted", X, "kinds.prefix(itemCodesListed)", "kinds.prefix(itemCodesListed + 1)"),
    Mutant("zeromorelisted", X, "others > 0", "others >= 0"),
    Mutant("fewestfirst", X, "$0.value > $1.value", "$0.value < $1.value"),
    Mutant("tiesreversed", X, "$0.key < $1.key", "$0.key > $1.key"),
    Mutant("othererrorwords", X, 'return "\\(error.domain) \\(error.code)"', "return error.localizedDescription", mode="stmt"),
    Mutant("itemasdomain", X, "(error as? CKError).map { codeAndName(of: $0.code) } ?? domainAndCode(of: error)", "domainAndCode(of: error)"),
    Mutant("codenamewrong", X, '"serverRejectedRequest"', '"failure"'),
    # The fallback name alone, an expression of its own (the first "unknown"; the second is a comment).
    Mutant("unknownunnamed", X, '"unknown"', '""', nth=0),
    # The words alone (the second "no errors"; the first is the doc comment's).
    Mutant("noitemsblank", X, '"no errors"', '""', nth=1),
]
