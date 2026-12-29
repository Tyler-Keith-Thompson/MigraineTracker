# Sources/EnvelopeEncryption

- The data keys health records are sealed with (AES-256-GCM, each named by an identifier, the HMAC of a label under it): a @Mockable DataKeyStore over a @Mockable Keychain seam (ThisDeviceOnly items) holding a DataKeyring, every key this device holds, each wrapped to its own X-Wing key (one Keychain item a key, up to 64), the current one, which new records are sealed with, the smallest identifier, so every device holding the same keys picks the same;
- dataKey(identifiedBy:) for a record sealed under another;
- keep(_:) for a key another device sent, and unwrap(_:authenticating:) for its envelope (X-Wing HPKE to this device's key, bound to what it names, a version byte first);
- makeDataKey(for:), whose DataKeyCreationGate.Purpose says who asks: while key sharing looks for another device's key the gate is held, and a key for the app's own records (.background) waits on it (awaitingSharedKey) while one for an entry the person logs (.personLogged) is made at once and joins the others' once the devices share;
- DataKeyError
