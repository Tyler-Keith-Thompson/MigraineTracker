# Sources/SharingRecord

- What Headfront has shared, recorded on the device as each item went out: SharedItem (an id, its Destination, PostHog or Axiom, its Kind, a usage event, a log line, performance data or a feature flag check, when it was sent and the JSON sent, its prettyJSON; Kind.isRecordedAsSent, false for performance data alone, whose JSON is the values an OTLP protobuf export held, not the bytes sent), a @Mockable SharingRecordStore (record(_:), items(), removeAll(), units of work; Container.sharingRecordStore, .cached, in memory under a key of its own; Container.sharingRecordFileStore(url), the app's, registered before PostHog's destination is made) over an actor holding one file of items each sealed alone under the data key (SealedSharedItem, bound to the label "SharedItem"), a binary plist written whole and atomically, complete until first unlock, out of backups;
- the first item makes the key as .background, and while none can be had (key sharing holds the creation gate, a locked Keychain) the items wait in memory, read back with the rest, and go with the next write;
- an item under a key no longer held is passed over;
- an item with the id of one recorded before, written or waiting, is kept once, as first recorded;
- recording nothing writes nothing and a read or a deletion of an empty record makes no key;
- SharingRecordRetention, 30 days (exactly 30 kept), newest first, the later recorded first on a tie, each kind held to a cap of its own so none pushes out another's: 2,000 usage events and log lines together, 200 exports of performance data, 3,000 flag checks (a month at one every 15 minutes);
- never synced;
- SharingRecordError (cannotRead, cannotSave, dataKeyUnavailable);
- SharingRecordExport, the JSON document a person exports (when, then each item's destination, kind, time and the JSON sent, sentJSON, or for performance data its values, sentValues, with sentAs "OTLP protobuf", or its text when it isn't JSON);
- SharedField and SentValue, a member sent with its value written as it was sent and its meaning
