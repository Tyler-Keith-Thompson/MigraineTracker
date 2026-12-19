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
# Not planted: _Keychain's read failure thrown as nil. The test host is entitled to the Keychain, and
# no query _Keychain builds makes a read fail there, so no test can bring one about; the
# KeychainError it throws is pinned through KeychainError(status). The real Keychain is reached in
# the iOS simulator alone (KeychainTests, inside tools/test_host), so the mutants of its calls below
# are caught there; the dictionaries' are caught on the Mac too, value by value.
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
# Not planted: the envelope's version check as `true`. The version byte read is bound into HPKE's
# info, so an envelope of another version fails to open: cannotUnwrap either way.
#
# Not planted: DataKeyring's guard for no keys, which a mutant can't remove without leaving its
# stored properties unset, and its `{ first, _ in first }`, which keeps either of two keys with one
# identifier: keys with one identifier are one key.
#
# Not planted: the `.failure` thrown when sealing a key to keep in the Keychain fails, beside the
# others above: HPKE seals to this device's own key, which is always an X-Wing key.
#
# EnvelopeEncryption.pins.json beside this file names the tests that caught each mutant; `just mutate`
# writes it, and it is committed. LIMIT, when set, is how many seconds a bundle may run under a
# mutant before it counts as caught (120 by default).

TESTS = ["EnvelopeEncryptionTests"]

D = "DataKey.swift"
S = "DataKeyStore.swift"
W = "WrappedDataKey.swift"
R = "DataKeyring.swift"
G = "DataKeyCreationGate.swift"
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

    # The store. `throw .missing` occurs in dataKey(identifiedBy:), then in keyring(); these come
    # before the mutants below that write one more.
    Mutant("identifiernotheldaslocked", S, "throw .missing", "throw .locked", mode="stmt", nth=0),
    Mutant("nokeyaslocked", S, "throw .missing", "throw .locked", mode="stmt", nth=1),
    # `throw .cannotUnwrap` occurs in unwrap(_:authenticating:), keyring() and privateKey(_:).
    Mutant("unwrapnoseedasmissing", S, "throw .cannotUnwrap", "throw .missing", mode="stmt", nth=0),
    Mutant("noseedasmissing", S, "throw .cannotUnwrap", "throw .missing", mode="stmt", nth=1),
    Mutant("badseedaslocked", S, "throw .cannotUnwrap", "throw .locked", mode="stmt", nth=2),
    Mutant("gateignored", S, "guard creationGate.admits(purpose) else { throw .awaitingSharedKey }", "", mode="stmt"),
    Mutant("envelopenotkept", S,
           "try keychain.keep(try Self.envelope(of: dataKey, to: deviceKey), account: .dataKeyAccount(slot: 0))", "", mode="stmt"),
    Mutant("madeinsecondslot", S, ".dataKeyAccount(slot: 0)", "String.dataKeyAccount(slot: 1)", nth=0),
    Mutant("laterslotsignored", S, "1 ..< Self.slotCount", "1 ..< 1"),
    Mutant("heldkeykeptagain", S, "guard held.identifier != dataKey.identifier else { return }", "", mode="stmt"),
    Mutant("otherheldkeystops", S, "continue", "return", mode="stmt"),
    Mutant("racedslotskipped", S,
           "if try heldKey(inSlot: slot, openedWith: deviceKey)?.identifier == dataKey.identifier { return }", "", mode="stmt"),
    # `throw .failure` occurs first where keep(_:) runs out of slots.
    Mutant("noroomkeepsnothing", S, "throw .failure", "return", mode="stmt", nth=0),
    Mutant("publickeyempty", S, "deviceKey().publicKey.rawRepresentation", "Data()"),
    Mutant("unwrapasthisdevice", S, ".sharing", "WrappingPurpose.thisDevice"),
    # The device key's seed is read by the unwrap, by keyring(), then by the device key it wraps to.
    Mutant("existingdevicekeyignored", S, "keychain.read(account: .deviceKeyAccount)", "Data?.none", nth=2),
    Mutant("devicekeynotkept", S, "try keychain.keep(made.seedRepresentation, account: .deviceKeyAccount)", "", mode="stmt"),
    Mutant("failureaslocked", S, "self = .failure", "self = .locked", mode="stmt"),
    Mutant("duplicateasfailure", S, "self = .alreadyExists", "self = .failure", mode="stmt"),
    # The first of these writes a `self = .locked` after the original.
    Mutant("lockedasfailure", S, "self = .locked", "self = .failure", mode="stmt", nth=0),

    # The envelope's layout and its wrapping.
    Mutant("infounversioned", W, 'Data("EnvelopeEncryption data key".utf8) + Data([version])', 'Data("EnvelopeEncryption data key".utf8)'),
    Mutant("purposesalike", W, 'Data("EnvelopeEncryption shared data key".utf8)', 'Data("EnvelopeEncryption data key".utf8)'),
    Mutant("unwrapinfochanged", W, "purpose.info(version: wrapped.version)", "Data()"),
    Mutant("versionreadwrong", W, "version = bytes[0]", "version = 2", mode="stmt"),
    Mutant("lengthunchecked", W, "bytes.count == SymmetricKeySize.bits256.bitCount / 8", "true"),
    Mutant("unwrapfailureasfailure", W, "throw .cannotUnwrap", "throw .failure", mode="stmt"),
    Mutant("shortenvelopeunchecked", W, "bytes.count > 1 + Self.encapsulatedKeyCount", "true"),
    Mutant("encapsulatedkeyshifted", W, "bytes[1 ... Self.encapsulatedKeyCount]", "bytes[0 ..< Self.encapsulatedKeyCount]"),
    Mutant("versionnotwritten", W, "Data([version]) + encapsulatedKey + ciphertext", "encapsulatedKey + ciphertext"),
    Mutant("sharedsealunauthenticated", W, "try sender.seal(message, authenticating: authenticatedData)", "try sender.seal(message)"),
    Mutant("sharedopenunauthenticated", W,
           "try recipient.open(wrapped.ciphertext, authenticating: authenticatedData)", "try recipient.open(wrapped.ciphertext)"),
    # `.sharing` occurs in the purpose's switch, then where an envelope is made for another device.
    Mutant("envelopeasthisdevice", W, ".sharing", "WrappingPurpose.thisDevice", nth=1),

    # The keyring. The current key's comparison comes first, then the listing's.
    Mutant("currentislast", R, "$0.identifier.lexicographicallyPrecedes($1.identifier)", "$1.identifier.lexicographicallyPrecedes($0.identifier)", nth=0),
    Mutant("listunsorted", R, "$0.identifier.lexicographicallyPrecedes($1.identifier)", "false", nth=1),
    Mutant("lookupignoresidentifier", R, "keys[identifier]", "keys.values.first"),

    # The creation gate.
    Mutant("openingholds", G, "held.withLock { $0 = false }", "", mode="stmt"),
    Mutant("heldmadeopen", G, "self.held = Mutex(held)", "self.held = Mutex(false)", mode="stmt"),
    # Whom a held gate admits: an entry the person logs always, anything else only once open.
    Mutant("personloggedwaits", G, "true", "!isHeld"),
    # The mutant before this one writes another `!isHeld` ahead of the background case's.
    Mutant("backgroundpasses", G, "!isHeld", "true", nth=1),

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
    Mutant("serviceignored", K, "self.service = service", 'self.service = "EnvelopeEncryption"', mode="stmt"),

    # The Keychain's calls, against the real Keychain in the iOS simulator.
    Mutant("nothingfoundthrows", K, "return nil", "throw KeychainError(errSecItemNotFound)", mode="stmt"),
    Mutant("founddatadropped", K, "return result as? Data", "return nil", mode="stmt"),
    # `throw KeychainError(status)` occurs in data(account:), then in add(_:account:).
    Mutant("addfailureignored", K, "throw KeychainError(status)", "return", mode="stmt", nth=1),
    Mutant("addgivenreadquery", K, "addition(of: data, account: account) as CFDictionary",
           "readQuery(account: account) as CFDictionary"),
    # The read's comes first, then the one the mutant before this one writes.
    Mutant("readgivenaddition", K, "readQuery(account: account) as CFDictionary",
           "addition(of: Data(), account: account) as CFDictionary", nth=0),
]
