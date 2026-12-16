# Planted bugs for EnvelopeEncryption; run with `just mutate EnvelopeEncryption`. See scripts/mutate.py.
#
# Each mutant is Mutant(name, file, old, new), where `old` occurs once in Sources/EnvelopeEncryption/<file>
# (or `nth=` picks one), and mode="stmt" replaces whole statements rather than an expression.
# Every mutant must be caught; one that survives needs a test, or a note here saying why it is
# equivalent to the original.
#
# Known equivalent mutants (they survive by design):
# - versionignored: the envelope's version byte not checked when it is parsed. The version read is
#   bound into HPKE's info, so an envelope whose first byte isn't 1 is opened under another info
#   than it was sealed under and fails: cannotUnwrap either way. The check stays so an envelope of a
#   later layout is never parsed as this one's.
#
# Not planted: _Keychain.swift's Security framework calls themselves. The Keychain refuses a process
# with no application identifier (errSecMissingEntitlement, -34018): an unsigned test binary on the
# Mac and Bazel's simulator test host both lack one, so no test can reach the real Keychain. The
# KeychainError it throws is pinned through KeychainError(status) instead, and the dictionaries the
# calls pass through readQuery(account:) and addition(of:account:), planted below.
#
# Not planted: SealingError.cannotSeal and the `.failure` thrown when generating the device key or
# sealing the wrapped key fails. CryptoKit's AES-GCM seal, X-Wing key generation and HPKE seal fail
# only on a broken random source, which no test can bring about.
#
# Not planted: the HPKE info on the sender alone. Changing it on both sides changes nothing a test
# can see; changing it on the recipient is `unwrapinfochanged`, which is the same bug seen from the
# other end.
#
# Not planted: the envelope's length guard as `>=`. An envelope of exactly the version byte and the
# encapsulated key then parses with an empty ciphertext, which HPKE refuses: cannotUnwrap either way.
#
# EnvelopeEncryption.pins.json beside this file names the tests that caught each mutant; `just mutate`
# writes it, and it is committed. LIMIT, when set, is how many seconds a bundle may run under a
# mutant before it counts as caught (120 by default).

TESTS = ["EnvelopeEncryptionTests"]

D = "DataKey.swift"
S = "DataKeyStore.swift"
E = "KeychainError.swift"
K = "_Keychain.swift"

MUTANTS = [
    Mutant("keytooshort", D, "SymmetricKey(size: .bits256)", "SymmetricKey(size: .bits128)"),
    Mutant("identifierunkeyed", D,
           "Data(HMAC<SHA256>.authenticationCode(for: Data.identifierLabel, using: symmetricKey).prefix(16))",
           "Data(count: 16)"),
    # `16` occurs in the doc comment, then in the mutant before this one, then in the prefix.
    Mutant("identifiershort", D, "16", "8", nth=2),
    Mutant("sealunauthenticated", D,
           "AES.GCM.seal(message, using: symmetricKey, authenticating: authenticatedData)",
           "AES.GCM.seal(message, using: symmetricKey)"),
    Mutant("openunauthenticated", D,
           "AES.GCM.open(AES.GCM.SealedBox(combined: sealed), using: symmetricKey, authenticating: authenticatedData)",
           "AES.GCM.open(AES.GCM.SealedBox(combined: sealed), using: symmetricKey)"),
    Mutant("openerrorasseal", D, "throw .cannotOpen", "throw .cannotSeal", mode="stmt"),
    # Each mutant writes its `old` and `new` into the file, so the ones after it count occurrences
    # in the mutated text. `throw .cannotUnwrap` first occurs in the missing seed's guard; the
    # mutant after it writes a second ahead of that one, so the unwrap's catch is then the third
    # and the device key's catch the fourth.
    Mutant("noseedasmissing", S, "throw .cannotUnwrap", "throw .missing", mode="stmt", nth=0),
    Mutant("missingascannotunwrap", S, "throw .missing", "throw .cannotUnwrap", mode="stmt", nth=0),
    Mutant("seedignored", S,
           "XWingMLKEM768X25519.PrivateKey(seedRepresentation: seed, publicKey: nil)",
           "XWingMLKEM768X25519.PrivateKey.generate()", nth=0),
    Mutant("unwrapinfochanged", S, ".wrappingInfo(version: wrapped.version)", "Data()"),
    Mutant("infounversioned", S, 'Data("EnvelopeEncryption data key".utf8) + Data([version])', 'Data("EnvelopeEncryption data key".utf8)'),
    Mutant("versionreadwrong", S, "version = bytes[0]", "version = 2", mode="stmt"),
    Mutant("lengthunchecked", S, "bytes.count == SymmetricKeySize.bits256.bitCount / 8", "true"),
    Mutant("unwrapfailureasfailure", S, "throw .cannotUnwrap", "throw .failure", mode="stmt", nth=2),
    # The device key's seed is read first by the unwrap, then by the device key it wraps to.
    Mutant("existingdevicekeyignored", S, "keychain.read(account: .deviceKeyAccount)", "Data?.none", nth=1),
    Mutant("badseedasfailure", S, "throw .cannotUnwrap", "throw .failure", mode="stmt", nth=3),
    Mutant("devicekeynotkept", S, "try keychain.keep(made.seedRepresentation, account: .deviceKeyAccount)", "", mode="stmt"),
    Mutant("envelopenotkept", S, "try keychain.keep(envelope, account: .dataKeyAccount)", "", mode="stmt"),
    Mutant("versionignored", S, "bytes[0] == Self.version", "true"),
    Mutant("shortenvelopeunchecked", S, "bytes.count > 1 + Self.encapsulatedKeyCount", "true"),
    Mutant("encapsulatedkeyshifted", S, "bytes[1 ... Self.encapsulatedKeyCount]", "bytes[0 ..< Self.encapsulatedKeyCount]"),
    Mutant("versionnotwritten", S, "Data([version]) + encapsulatedKey + ciphertext", "encapsulatedKey + ciphertext"),
    Mutant("failureaslocked", S, "self = .failure", "self = .locked", mode="stmt"),
    Mutant("duplicateasfailure", S, "self = .alreadyExists", "self = .failure", mode="stmt"),
    # The first of these writes a `self = .locked` after the original.
    Mutant("lockedasfailure", S, "self = .locked", "self = .failure", mode="stmt", nth=0),
    Mutant("duplicatestatusasfailure", E, "self = .duplicateItem", "self = .failure", mode="stmt"),
    Mutant("lockedstatusasfailure", E, "self = .interactionNotAllowed", "self = .failure", mode="stmt"),
    # The two mutants before this one each write a `self = .failure` ahead of the default's.
    Mutant("otherstatusasduplicate", E, "self = .failure", "self = .duplicateItem", mode="stmt", nth=2),

    # The Keychain's dictionaries.
    Mutant("accessiblewithoutdeviceonly", K, "kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly", "kSecAttrAccessibleAfterFirstUnlock"),
    Mutant("synchronizable", K, "false", "true"),
    # `true` is the read query's kSecReturnData, then the mutant before this one's, then
    # kSecUseDataProtectionKeychain's.
    Mutant("filekeychain", K, "true", "false", nth=2),
    Mutant("nodatareturned", K, "true", "false", nth=0),
    Mutant("everymatch", K, "kSecMatchLimitOne", "kSecMatchLimitAll"),
    # The logger's subsystem is the first "EnvelopeEncryption".
    Mutant("otherservice", K, '"EnvelopeEncryption"', '"Other"', nth=1),
]
