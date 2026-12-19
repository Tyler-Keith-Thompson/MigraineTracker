import CloudKit

// The record types and field names the server's schema holds: renaming one is a schema change,
// and a device on an earlier version would read the new records as none.
extension CKRecord.RecordType {
    /// The type of a ``DeviceRecord``.
    static let device = "Device"
    /// The type of a ``WrappedKeyRecord``.
    static let wrappedKey = "WrappedKey"
}

extension DeviceRecord {
    /// The device `record` holds.
    ///
    /// - Throws: ``KeySharingError/failure`` when it isn't a device's record, or lacks a field.
    package init(_ record: CKRecord) throws(KeySharingError) {
        guard record.recordType == .device,
              let publicKey = record["publicKey"] as? Data,
              let kind = record["kind"] as? String,
              let firstSeen = record["firstSeen"] as? Date
        else { throw .failure }
        self.init(identifier: record.recordID.recordName, publicKey: publicKey, kind: kind, firstSeen: firstSeen)
    }

    /// The device as a record in `zone`, named by its identifier.
    package func record(in zone: CKRecordZone.ID) -> CKRecord {
        let record = CKRecord(recordType: .device, recordID: CKRecord.ID(recordName: identifier, zoneID: zone))
        record["publicKey"] = publicKey
        record["kind"] = kind
        record["firstSeen"] = firstSeen
        return record
    }
}

extension WrappedKeyRecord {
    /// The envelope `record` holds.
    ///
    /// - Throws: ``KeySharingError/failure`` when it isn't an envelope's record, or lacks a field.
    package init(_ record: CKRecord) throws(KeySharingError) {
        guard record.recordType == .wrappedKey,
              let device = record["device"] as? String,
              let keyIdentifier = record["keyIdentifier"] as? Data,
              let envelope = record["envelope"] as? Data
        else { throw .failure }
        self.init(device: device, keyIdentifier: keyIdentifier, envelope: envelope)
    }

    /// The envelope as a record in `zone`, named by ``name``.
    package func record(in zone: CKRecordZone.ID) -> CKRecord {
        let record = CKRecord(recordType: .wrappedKey, recordID: CKRecord.ID(recordName: name, zoneID: zone))
        record["device"] = device
        record["keyIdentifier"] = keyIdentifier
        record["envelope"] = envelope
        return record
    }
}
